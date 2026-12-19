import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:aevor/services/upload.dart';
import 'package:aevor/services/link.dart';
import 'package:dio/dio.dart';

Future<void> main(List<String> argsOnDisk) async {
  final profile = parseQr(stdin.readLineSync()!);
  final port = profile['port'] as int;
  final wrong = Link('127.0.0.1', port, '0' * 64);
  try {
    await wrong.dio.get('health');
    throw StateError('pin was not enforced');
  } on DioException {
    stdout.writeln('Rejected wrong pin');
  } finally {
    wrong.close();
  }
  final api = Link('127.0.0.1', port, profile['fp']);
  try {
    await api.verify(profile);
    final connected = Completer<void>();
    await api.listen((e) {
      if (e == 'server.connected' && !connected.isCompleted) {
        connected.complete();
      }
    }, () {});
    await connected.future.timeout(const Duration(seconds: 5));
    await Upload(api, 'test', '').folder('Gửi');
    final block = Uint8List.fromList(
      List.generate(1024 * 1024, (i) => i % 256),
    );
    final tail = Uint8List.fromList(List.generate(256, (i) => i));
    await Upload(api, 'test', 'Gửi').send(
      'dữ liệu.bin',
      2097408,
      Stream.fromIterable([block, block, tail]),
      (_) {},
    );
    stdout.writeln('PASS folder / multi-chunk upload / SHA256');
    final page = await api.files('test', profile['folder']);
    final entry = (page['items'] as List).singleWhere(
      (e) => e['name'] == 'Tiếng Việt.txt',
    );
    final args = {'drive': 'test', 'path': entry['path']};
    final a = await api.dio.get(
      'files/download',
      queryParameters: args,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Range': 'bytes=0-3'},
      ),
    );
    final b = await api.dio.get(
      'files/download',
      queryParameters: args,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {'Range': 'bytes=4-', 'If-Match': a.headers.value('etag')},
      ),
    );
    if (String.fromCharCodes([...a.data, ...b.data]) != '0123456789') {
      throw StateError('bad content');
    }
    if (profile['large'] == true) {
      final entry = (page['items'] as List).singleWhere(
        (e) => e['name'] == 'large.bin',
      );
      await api.dio.download(
        'files/download',
        argsOnDisk.single,
        queryParameters: {'drive': 'test', 'path': entry['path']},
      );
    }
    stdout.writeln('PASS TLS / pair / WSS / Unicode / Range + If-Match');
  } finally {
    api.close();
  }
}
