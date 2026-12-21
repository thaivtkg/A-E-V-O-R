import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../services/link.dart';
import '../services/upload.dart';
import '../services/queue.dart';

final sessionProvider = ChangeNotifierProvider((ref) => Session());

class Session extends ChangeNotifier with WidgetsBindingObserver {
  final downloads = Queue();
  Upload? upload;
  String? uploadDriveName, uploadFile, uploadNotice;
  bool uploadNoticeError = false;
  bool uploadRetrying = false;
  int uploadDone = 0, uploadTotal = 0;
  double uploadProgress = 0;
  Json config = {}, peers = {};
  Link? link;
  List<Json> drives = [];
  String state = 'search', manual = '';
  bool initialized = false,
      connecting = false,
      foreground = true,
      picking = false;
  int revision = 0, attempt = 0;
  Timer? retry, health, eventsRetry;
  int statusFailures = 0;
  bool get uploading => upload != null;
  bool get keepAlive => picking || uploading || downloads.busy;
  Json? get profile => config['pc'];
  bool get english => config['en'] == true;
  String tr(String vi, String en) => english ? en : vi;
  Future<void> save() async {
    downloads.english = english;
    await native.invokeMethod('write', jsonEncode(config));
    notifyListeners();
  }

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    foreground =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    try {
      config = jsonDecode(await native.invokeMethod('read'));
      downloads.english = english;
      await downloads.init();
      initialized = true;
      native.setMethodCallHandler((call) async {
        if (call.method == 'timeout') {
          upload?.cancel.cancel();
          downloads.timeout();
          return;
        }
        if (call.method == 'found') {
          final peer = Map<String, dynamic>.from(call.arguments);
          if (!lan(peer['ip'])) return;
          peers["${peer['id']}@${peer['ip']}"] = peer;
          if (profile == null) state = 'unpaired';
          if (foreground &&
              peer['id'] == profile?['id'] &&
              link == null &&
              !connecting) {
            unawaited(connect());
          }
          notifyListeners();
        }
      });
      health = Timer.periodic(const Duration(seconds: 24), (_) {
        if (foreground && link != null) refresh();
      });
      if (foreground) await search();
    } catch (_) {
      state = 'error';
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!initialized) return;
    if (state == AppLifecycleState.resumed) {
      final wasBackground = !foreground;
      foreground = true;
      if (link != null) {
        if (wasBackground || link!.ws == null) {
          unawaited(refresh());
          if (link!.ws == null) unawaited(listenForEvents(link!));
        }
      } else if (!connecting) {
        unawaited(search());
      }
      return;
    }
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (state != AppLifecycleState.detached && keepAlive) {
        return;
      }
      if (!foreground) return;
      foreground = false;
      retry?.cancel();
      eventsRetry?.cancel();
      statusRetry?.cancel();
      if (!uploading && !downloads.busy) {
        link?.disconnectEvents();
      }
    }
  }

  void cancelUpload() {
    upload?.cancel.cancel();
  }

  void dismissUploadNotice() {
    if (uploadNotice == null) return;
    uploadNotice = null;
    uploadNoticeError = false;
    notifyListeners();
  }

  Future<void> startUpload({
    required Link api,
    required String drive,
    required String driveName,
    required String path,
    required List<String> uris,
  }) async {
    if (upload != null || uris.isEmpty || link != api) return;
    int currentSize = 0, currentOffset = 0;
    void report({bool finished = false}) {
      final data = transferNotice(
        upload: true,
        english: english,
        name: uploadFile ?? '',
        count: finished ? uris.length : 1,
        offset: currentOffset,
        total: finished && uris.length > 1 ? 0 : currentSize,
        retry: uploadRetrying,
        finished: finished,
      );
      unawaited(
        native.invokeMethod<void>('progress', data).catchError((Object e) {
          downloads.warning = 'BACKGROUND_UNAVAILABLE';
        }),
      );
    }

    uploadRetrying = false;
    final job = Upload(
      api,
      drive,
      path,
      onRetry: (retrying) {
        uploadRetrying = retrying;
        report();
        notifyListeners();
      },
    );
    upload = job;
    uploadDriveName = driveName;
    uploadTotal = uris.length;
    uploadDone = 0;
    uploadFile = '';
    uploadProgress = 0;
    uploadNotice = null;
    uploadNoticeError = false;
    notifyListeners();
    var sent = 0;
    var lastNotify = 0;
    try {
      await native.invokeMethod('uploadBusy', true);
      try {
        for (final uri in uris) {
          if (job.cancel.isCancelled) break;
          final info = (await native.invokeMapMethod<String, dynamic>(
            'sourceOpen',
            uri,
          ))!;
          try {
            final String file = info['name'];
            final int size = info['size'];
            uploadFile = file;
            currentSize = size;
            currentOffset = 0;
            report();
            uploadProgress = 0;
            notifyListeners();
            await job.checkDestination();
            await job.send(file, size, _readUploadSource(), (offset) {
              final fraction = size == 0 ? 1.0 : offset / size;
              final now = DateTime.now().millisecondsSinceEpoch;
              if (fraction >= 1.0 || now - lastNotify >= 350) {
                lastNotify = now;
                uploadProgress = fraction;
                notifyListeners();
                currentOffset = offset;
                report();
              }
            });
            sent++;
            uploadDone = sent;
            if (sent == uris.length) {
              currentOffset = size;
              report(finished: true);
            }
            uploadProgress = 1.0;
            notifyListeners();
          } finally {
            await native.invokeMethod('sourceClose');
          }
        }
        if (job.cancel.isCancelled) {
          uploadNotice =
              "${tr('Đã gửi $sent', 'Sent $sent')} · ${tr('Đã hủy', 'Cancelled')}";
          uploadNoticeError = true;
        } else {
          uploadNotice = tr(
            'Đã gửi $sent tập tin vào $driveName',
            'Sent $sent files to $driveName',
          );
          uploadNoticeError = false;
        }
      } finally {
        await native.invokeMethod('uploadBusy', false);
      }
    } catch (e) {
      final reason = job.cancel.isCancelled
          ? tr('Đã hủy', 'Cancelled')
          : uploadErrorMessage(e, tr);
      uploadNotice = "${tr('Đã gửi $sent', 'Sent $sent')} · $reason";
      uploadNoticeError = true;
    } finally {
      upload = null;
      uploadFile = null;
      uploadDriveName = null;
      uploadProgress = 0;
      notifyListeners();
      if (foreground) {
        await refresh();
      } else if (!keepAlive) {
        link?.disconnectEvents();
      }
    }
  }

  Stream<Uint8List> _readUploadSource() async* {
    while (true) {
      final chunk = (await native.invokeMethod<Uint8List>('sourceRead'))!;
      if (chunk.isEmpty) return;
      yield chunk;
    }
  }

  Future<void> search() async {
    if (link == null) state = 'search';
    notifyListeners();
    try {
      await native.invokeMethod('scan');
    } catch (_) {
      state = 'discovery';
    }
    if (profile != null && link == null) {
      await connect();
    } else if (profile == null) {
      state = 'unpaired';
      notifyListeners();
    }
  }

  Json? queuedQr;
  Link? connectingApi;
  Future<void> connect([Json? qr]) async {
    if (connecting && qr != null) {
      queuedQr = qr;
      connectingApi?.close();
      return;
    }
    if (connecting) return;
    final pc = qr ?? profile;
    if (pc == null) return;
    connecting = true;
    retry?.cancel();
    clear();
    state = 'search';
    notifyListeners();
    final candidates = peers.values.where((e) => e['id'] == pc['id']);
    final options = <String>{
      if (manual.isNotEmpty) manual,
      for (final peer in candidates) "${peer['ip']}:${peer['port']}",
      if (pc['last'] != null) pc['last'],
      for (final ip in pc['ips']) "$ip:${pc['port']}",
    };
    String reason = 'offline';
    try {
      for (final address in options) {
        if (queuedQr != null) break;
        Link? api;
        try {
          final parts = address.split(':');
          api = Link(parts.first, int.parse(parts.last), pc['fp']);
          connectingApi = api;
          await api.verify(pc);
          pc['last'] = address;
          config['pc'] = pc;
          await save();
          link = api;
          await refresh();
          if (link == api) {
            if (statusFailures == 0) attempt = 0;
            if (foreground) unawaited(listenForEvents(api));
          }
          return;
        } on DioException catch (e) {
          if (e.response?.statusCode == 401 || e.response?.statusCode == 429) {
            reason = 'denied';
            api?.close();
            break;
          }
          if (e.type == DioExceptionType.badCertificate) reason = 'pin';
        } on FormatException {
          reason = 'protocol';
        } on Exception {
          reason = 'offline';
        }
        api?.close();
        link = null;
      }
      if (await native.invokeMethod<bool>('network') == false &&
          reason == 'offline') {
        reason = 'network';
      }
      state = reason;
      if (foreground && profile != null && reason != 'denied') schedule();
    } finally {
      connectingApi = null;
      connecting = false;
      final pending = queuedQr;
      queuedQr = null;
      if (pending != null) unawaited(connect(pending));
      notifyListeners();
    }
  }

  Future<void> listenForEvents(Link api) async {
    if (!foreground || link != api) return;
    try {
      await api.listen((event) {
        if (foreground &&
            link == api &&
            (event.startsWith('usb.') ||
                event == 'files.changed' ||
                event == 'server.connected')) {
          unawaited(refresh());
        }
      }, () => retryEvents(api));
    } on Exception {
      retryEvents(api);
    }
  }

  void retryEvents(Link api) {
    if (!foreground || link != api) return;
    eventsRetry?.cancel();
    eventsRetry = Timer(const Duration(seconds: 5), () {
      if (!foreground || link != api) return;
      unawaited(refresh());
      unawaited(listenForEvents(api));
    });
  }

  int request = 0;
  Timer? statusRetry;
  Future<void> refresh() async {
    final api = link;
    if (api == null) return;
    final index = ++request;
    try {
      final data = (await api.dio.get('status')).data;
      if (index != request || link != api) return;
      statusFailures = 0;
      statusRetry?.cancel();
      final previous = drives;
      drives = List<Json>.from(data['drives']);
      final ids = drives
          .where((d) => d['shared'])
          .map((d) => d['id'] as String)
          .toSet();
      state = data['paused']
          ? 'paused'
          : drives.isEmpty
          ? (previous.isEmpty ? 'waiting' : 'removed')
          : ids.isEmpty
          ? 'private'
          : 'ready';
      downloads.connect(api, profile!['id'], ids);
      revision++;
      notifyListeners();
    } on DioException catch (error) {
      if (api != link || index != request) return;
      final code = error.response?.statusCode;
      if (code == 401 || code == 403) {
        clear();
        state = 'denied';
        notifyListeners();
      } else if (!foreground || uploading) {
        return;
      } else if (++statusFailures >= 2) {
        lost();
      } else {
        statusRetry?.cancel();
        statusRetry = Timer(const Duration(seconds: 2), refresh);
      }
    }
  }

  void clear() {
    eventsRetry?.cancel();
    statusRetry?.cancel();
    statusFailures = 0;
    final old = link;
    link = null;
    drives = [];
    downloads.connect(null, null, {});
    old?.close();
    revision++;
  }

  void schedule() {
    retry?.cancel();
    if (!foreground) return;
    retry = Timer(Duration(seconds: min(30, 1 << min(5, attempt++))), search);
  }

  void lost() {
    clear();
    state = 'offline';
    notifyListeners();
    schedule();
  }

  Future<void> forget() async {
    retry?.cancel();
    clear();
    config.remove('pc');
    manual = '';
    state = 'unpaired';
    await save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    retry?.cancel();
    health?.cancel();
    clear();
    super.dispose();
  }
}
