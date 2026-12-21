import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:dio/dio.dart';

import 'link.dart';

const native = MethodChannel('aevor');
String safeName(String s) {
  if (s.isEmpty ||
      s == '.' ||
      s == '..' ||
      s.contains('/') ||
      s.contains('\\') ||
      s.contains('\x00')) {
    throw const FormatException('INVALID_PATH');
  }
  return s;
}

bool validRange(int start, int total, int? status, String? range, int? length) {
  return length == total - start &&
      (start == 0
          ? status == 200
          : status == 206 && range == 'bytes $start-${total - 1}/$total');
}

Map<String, dynamic> transferNotice({
  required bool upload,
  required bool english,
  required String name,
  required int count,
  required int offset,
  required int total,
  bool retry = false,
  bool finished = false,
}) {
  String tr(String vi, String en) => english ? en : vi;
  final direction = upload
      ? tr('Gửi lên USB', 'Upload')
      : tr('Tải xuống', 'Download');
  final percent = total > 0 ? (offset * 100 ~/ total).clamp(0, 100) : -1;
  String amount(int n) =>
      n < 1048576 ? '$n B' : '${(n / 1048576).toStringAsFixed(1)} MiB';
  final state = retry
      ? tr(' · Đang kết nối lại', ' · Reconnecting')
      : finished
      ? tr(' · Hoàn tất', ' · Complete')
      : '';
  final label = count > 1 ? tr('$count tệp', '$count files') : name;
  final stats = total > 0 ? '${amount(offset)} / ${amount(total)} · ' : '';
  return {
    'upload': upload,
    'finished': finished,
    'percent': percent,
    'title':
        '$direction$state${!finished && percent >= 0 ? " · $percent%" : ""}',
    'text': '$stats$label',
  };
}

class Queue extends ChangeNotifier {
  late Database db;
  late String base;
  final jobs = <Json>[];
  final running = <int, CancelToken>{};
  final stops = <int, String>{};
  Link? link;
  String? server;
  Set<String> available = {};
  String? warning;
  bool busy = false;
  bool english = false;
  int lastUpdate = 0;
  void timeout() {
    for (final id in running.keys.toList()) {
      stops[id] = 'paused';
      running[id]?.cancel();
    }
    for (final j in jobs.where((e) => e['state'] == 'waiting')) {
      j['state'] = 'paused';
      unawaited(save(j));
    }
    warning = 'BACKGROUND_TIMEOUT';
    notifyListeners();
  }

  bool retrying(Json j) =>
      j['state'] == 'waiting' &&
      j['retryAt'] != null &&
      j['retryAt'] > 0 &&
      ready(j);
  void updateProgress({bool force = false, Json? done}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (done == null && (!busy || !force && now - lastUpdate < 1200)) return;
    lastUpdate = now;
    final items = done == null
        ? jobs
              .where((j) => running.containsKey(j['id']) || retrying(j))
              .toList()
        : [done];
    if (items.isEmpty) return;
    final notice = transferNotice(
      upload: false,
      english: english,
      name: items.first['name'],
      count: items.length,
      offset: items.fold<int>(0, (n, j) => n + ((j['bytes'] ?? 0) as int)),
      total: items.fold<int>(0, (n, j) => n + (j['size'] as int)),
      retry: items.any((j) => retrying(j) || j['probing'] == true),
      finished: done != null,
    );
    unawaited(
      native.invokeMethod<void>('progress', notice).catchError((Object e) {
        warning = 'BACKGROUND_UNAVAILABLE';
      }),
    );
  }

  Future<void> init() async {
    base = '${await native.invokeMethod<String>('base')}/offline';
    await Directory(base).create(recursive: true);
    db = await openDatabase(
      'aevor.db',
      version: 1,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE jobs(id INTEGER PRIMARY KEY AUTOINCREMENT,server TEXT,drive TEXT,path TEXT,name TEXT,size INTEGER,etag TEXT,state TEXT,dest TEXT)',
      ),
    );
    for (final row in await db.query('jobs', orderBy: 'id DESC')) {
      final j = Map<String, dynamic>.of(row);
      if (j['state'] == 'running') j['state'] = 'waiting';
      if (j['state'] == 'waiting' &&
          j['dest'] != null &&
          await File(j['dest']).exists() &&
          !await part(j).exists()) {
        j['state'] = 'done';
      }
      if (await part(j).exists()) j['bytes'] = await part(j).length();
      jobs.add(j);
    }
  }

  File part(Json j) => File('$base/${j['id']}.part');
  Future<void> save(Json j) async {
    await db.update(
      'jobs',
      {
        for (final k in ['state', 'etag', 'dest', 'size']) k: j[k],
      },
      where: 'id=?',
      whereArgs: [j['id']],
    );
    notifyListeners();
  }

  Future<void> add(Json item, String drive, {String prefix = ''}) async {
    final api = link!;
    final owner = server!;
    final name = safeName(item['name']);
    if (item['dir']) {
      int offset = 0;
      do {
        final page = await api.files(drive, item['path'], offset: offset);
        for (final child in page['items']) {
          if (api != link) throw const SocketException('Disconnected');
          await add(child, drive, prefix: '$prefix$name/');
          offset++;
        }
        if (offset >= page['total'] || page['items'].isEmpty) break;
      } while (true);
      return;
    }
    final j = <String, dynamic>{
      'server': owner,
      'drive': drive,
      'path': item['path'],
      'name': '$prefix$name',
      'size': item['size'],
      'state': 'waiting',
    };
    j['id'] = await db.insert('jobs', j);
    jobs.insert(0, j);
    pump();
    notifyListeners();
  }

  void connect(Link? api, String? id, Set<String> drives) {
    link = api;
    server = id;
    available = drives;
    for (final j in jobs) {
      if (!ready(j) && running.containsKey(j['id'])) running[j['id']]!.cancel();
    }
    pump();
  }

  bool ready(Json j) =>
      link != null && j['server'] == server && available.contains(j['drive']);
  void pump() {
    for (final j in jobs.reversed.toList()) {
      if (running.length >= 2) break;
      int id = j['id'];
      if (j['state'] != 'waiting' ||
          !ready(j) ||
          running.containsKey(id) ||
          (j['retryAt'] ?? 0) > DateTime.now().millisecondsSinceEpoch) {
        continue;
      }
      final cancel = CancelToken();
      running[id] = cancel;
      j['probing'] = retrying(j);
      j['state'] = 'running';
      unawaited(run(j, link!, cancel));
    }
    final active = running.isNotEmpty || jobs.any(retrying);
    if (busy != active) {
      if (running.isNotEmpty) warning = null;
      busy = active;
      native.invokeMethod<void>('busy', busy).catchError((Object e) {
        warning = 'BACKGROUND_UNAVAILABLE';
        notifyListeners();
      });
    }
    updateProgress(force: true);
  }

  Future<void> command(Json j, String state) async {
    int id = j['id'];
    if (running.containsKey(id)) {
      stops[id] = state;
      running[id]!.cancel();
      return;
    }
    if (state == 'delete') {
      final f = File(j['dest']);
      if (await f.exists()) await f.delete();
    }
    if (state == 'cancel' || state == 'delete') {
      if (await part(j).exists()) await part(j).delete();
      await db.delete('jobs', where: 'id=?', whereArgs: [id]);
      jobs.remove(j);
      pump();
      notifyListeners();
      return;
    }
    if (j['state'] == 'changed' && state == 'waiting') {
      if (await part(j).exists()) await part(j).delete();
      j['etag'] = null;
      j['bytes'] = 0;
    }
    j['retryAt'] = 0;
    j['state'] = state;
    await save(j);
    pump();
  }

  Future<void> run(Json j, Link api, CancelToken cancel) async {
    final int id = j['id'];
    final file = part(j);
    String result = 'waiting';
    try {
      await save(j);
      final offset = await file.exists() ? await file.length() : 0;
      if (offset > 0 && j['etag'] == null) {
        throw const FormatException('changed');
      }
      final args = {'drive': j['drive'], 'path': j['path']};
      final response = await api.dio.get<ResponseBody>(
        'files/download',
        queryParameters: args,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: offset == 0
              ? {}
              : {'Range': 'bytes=$offset-', 'If-Match': j['etag']},
        ),
      );
      final tag = response.headers.value('etag');
      final length = int.tryParse(
        response.headers.value('content-length') ?? '',
      );
      if (offset == 0 && length != null) j['size'] = length;
      final int total = j['size'];
      if (tag == null ||
          offset > 0 && tag != j['etag'] ||
          !validRange(
            offset,
            total,
            response.statusCode,
            response.headers.value('content-range'),
            length,
          )) {
        throw const FormatException('changed');
      }
      if ((await native.invokeMethod<int>('space'))! <
          total - offset + 1048576) {
        throw const FileSystemException('INSUFFICIENT_STORAGE');
      }
      j['probing'] = false;
      j['etag'] = tag;
      updateProgress(force: true);
      j['dest'] = '$base/$id/${j['name']}';
      await save(j);
      final out = await file.open(mode: FileMode.append);
      int n = offset, last = 0;
      final clock = Stopwatch()..start();
      try {
        await for (final chunk in response.data!.stream) {
          if (cancel.isCancelled) break;
          if (n + chunk.length > total) throw const FormatException('changed');
          await out.writeFrom(chunk);
          n += chunk.length;
          j['bytes'] = n;
          if (clock.elapsedMilliseconds - last > 400) {
            last = clock.elapsedMilliseconds;
            updateProgress();
            j['speed'] = ((n - offset) * 1000 / last).round();
            notifyListeners();
          }
        }
        await out.flush();
      } finally {
        await out.close();
      }
      if (n == total && !cancel.isCancelled) {
        final dest = File(j['dest']);
        await dest.parent.create(recursive: true);
        await file.rename(dest.path);
        result = 'done';
        updateProgress(done: j);
      }
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 412 || code == 416) result = 'changed';
      if (code == 403 || code == 401) result = 'denied';
      if (code == 404) {
        try {
          final drives = (await api.dio.get('drives')).data as List;
          if (drives.any((d) => d['id'] == j['drive'])) result = 'missing';
        } on Exception {
          result = 'waiting';
        }
      }
      if (e.type == DioExceptionType.cancel) result = 'waiting';
    } on SocketException {
      result = 'waiting';
    } on HttpException {
      result = 'waiting';
    } on FormatException {
      result = 'changed';
    } on FileSystemException {
      result = 'storage';
    } on Exception {
      result = 'error';
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
      running.remove(id);
      j['speed'] = 0;
      if (result != 'done') result = stops.remove(id) ?? result;
      if (result == 'waiting') {
        final delay = min(30, 1 << min(5, ((j['failures'] ?? 0) as int) + 1));
        j['failures'] = (j['failures'] ?? 0) + 1;
        j['retryAt'] = DateTime.now().millisecondsSinceEpoch + delay * 1000;
        Timer(Duration(seconds: delay), pump);
      }
      j['state'] = result;
      if (result == 'cancel') {
        await command(j, 'cancel');
      } else {
        await save(j);
      }
      pump();
    }
  }
}
