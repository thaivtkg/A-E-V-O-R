import 'dart:async';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'link.dart';

class _Hash implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

class Upload {
  final Link api;
  final String drive, path;
  final cancel = CancelToken();
  Upload(this.api, this.drive, this.path);

  Json target(String name) => {'drive': drive, 'path': path, 'name': name};
  Future<void> folder(String name) async {
    await api.dio.post('folders', data: target(name), cancelToken: cancel);
  }

  Future<void> send(
    String name,
    int size,
    Stream<Uint8List> source,
    void Function(int) progress,
  ) async {
    final dio = api.dio;
    final started = await dio.post(
      'uploads',
      data: {...target(name), 'size': size},
      cancelToken: cancel,
    );
    final url = "uploads/${started.data['id']}";
    var offset = 0;
    final hash = _Hash();
    final digest = sha256.startChunkedConversion(hash);
    try {
      await for (final bytes in source) {
        if (bytes.isEmpty) continue;
        if (offset + bytes.length > size) throw StateError('SOURCE_CHANGED');
        digest.add(bytes);
        for (var attempt = 0; ; attempt++) {
          try {
            final reply = await dio.put(
              url,
              queryParameters: {'offset': offset},
              data: Stream<Uint8List>.value(bytes),
              options: Options(
                contentType: 'application/octet-stream',
                headers: {'Content-Length': bytes.length},
                sendTimeout: const Duration(seconds: 30),
              ),
              cancelToken: cancel,
            );
            if (reply.data['offset'] != offset + bytes.length) {
              throw StateError('INVALID_OFFSET');
            }
            break;
          } on DioException catch (e) {
            if (cancel.isCancelled || attempt >= 2 || e.response != null) {
              rethrow;
            }
            await Future<void>.delayed(Duration(seconds: 1 << attempt));
            final remote = (await dio.get(
              url,
              cancelToken: cancel,
            )).data['offset'];
            if (remote == offset + bytes.length) break;
            if (remote != offset) throw StateError('INVALID_OFFSET');
          }
        }
        offset += bytes.length;
        progress(offset);
      }
      digest.close();
      if (offset != size) throw StateError('SOURCE_CHANGED');
      final sum = hash.value.toString();
      final result = await dio.post(
        '$url/complete',
        data: {'sha256': sum},
        cancelToken: cancel,
      );
      if (result.data['sha256'] != sum || result.data['size'] != size) {
        throw StateError('CHECKSUM_MISMATCH');
      }
    } catch (_) {
      try {
        await dio.delete(url).timeout(const Duration(seconds: 4));
      } catch (_) {
        // Agent expires disconnected uploads independently.
      }
      rethrow;
    }
  }
}
