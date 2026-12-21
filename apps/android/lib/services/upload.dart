import 'dart:async';
import 'dart:io';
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
  final void Function(bool)? onRetry;
  Upload(this.api, this.drive, this.path, {this.onRetry});

  bool _transient(DioException e) {
    final status = e.response?.statusCode;
    if (status != null) {
      final body = e.response?.data;
      return const [408, 429, 500, 502, 503, 504].contains(status) ||
          status == 409 && body is Map && body['detail'] == 'INVALID_OFFSET';
    }
    return const [
          DioExceptionType.connectionError,
          DioExceptionType.connectionTimeout,
          DioExceptionType.receiveTimeout,
          DioExceptionType.sendTimeout,
        ].contains(e.type) ||
        e.error is SocketException ||
        e.error is HttpException;
  }

  Future<void> _chunk(String url, int offset, Uint8List bytes) async {
    final end = offset + bytes.length;
    final elapsed = Stopwatch();
    var probe = false;
    var delay = 1;
    try {
      while (true) {
        try {
          if (probe) {
            final response = await api.dio.get(
              url,
              cancelToken: cancel,
              options: Options(receiveTimeout: const Duration(seconds: 10)),
            );
            final remote = response.data['offset'];
            if (remote == end) return;
            if (remote != offset) throw StateError('INVALID_OFFSET');
          }
          final reply = await api.dio.put(
            url,
            queryParameters: {'offset': offset},
            data: Stream<Uint8List>.value(bytes),
            options: Options(
              contentType: 'application/octet-stream',
              headers: {'Content-Length': bytes.length},
              sendTimeout: const Duration(seconds: 60),
              receiveTimeout: const Duration(seconds: 60),
            ),
            cancelToken: cancel,
          );
          if (reply.data['offset'] != end) throw StateError('INVALID_OFFSET');
          return;
        } on DioException catch (e) {
          if (cancel.isCancelled || !_transient(e)) rethrow;
          // The desktop expires inactive uploads after 180 seconds. Keep
          // only this chunk until the agent confirms its exact byte offset.
          if (!probe) {
            probe = true;
            elapsed.start();
            onRetry?.call(true);
          }
          if (elapsed.elapsed.inSeconds + delay > 110) rethrow;
          await Future.any<void>([
            Future<void>.delayed(Duration(seconds: delay)),
            cancel.whenCancel.then<void>((e) => throw e),
          ]);
          if (delay < 8) delay *= 2;
        }
      }
    } finally {
      if (probe) onRetry?.call(false);
    }
  }

  Json target(String name) => {'drive': drive, 'path': path, 'name': name};

  // A document picker can outlive the HTTP connection. Recheck the drive
  // with a safe GET rather than replaying POST /uploads on a lost response.
  Future<void> checkDestination() async {
    try {
      for (var attempt = 0; ; attempt++) {
        try {
          final reply = await api.dio.get<List>('drives', cancelToken: cancel);
          final driveInfo = reply.data
              ?.where((d) => d['id'] == drive)
              .firstOrNull;
          if (driveInfo == null) throw StateError('USB_NOT_CONNECTED');
          if (driveInfo['writable'] != true) throw StateError('WRITE_DENIED');
          return;
        } on DioException catch (e) {
          if (!_transient(e) || cancel.isCancelled || attempt >= 3) rethrow;
          if (attempt == 0) onRetry?.call(true);
          await Future.any<void>([
            Future<void>.delayed(Duration(seconds: 1 << attempt)),
            cancel.whenCancel.then<void>((e) => throw e),
          ]);
        }
      }
    } finally {
      onRetry?.call(false);
    }
  }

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
        await _chunk(url, offset, bytes);
        offset += bytes.length;
        progress(offset);
      }
      digest.close();
      if (offset != size) throw StateError('SOURCE_CHANGED');
      final sum = hash.value.toString();
      final result = await dio.post(
        '$url/complete',
        data: {'sha256': sum},
        options: Options(receiveTimeout: const Duration(seconds: 120)),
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

String uploadErrorMessage(Object e, String Function(String, String) t) {
  final data = e is DioException ? e.response?.data : null;
  final code = data is Map
      ? data['detail']
      : e is StateError
      ? e.message
      : null;
  final diagnostic = e is DioException
      ? (e.response?.statusCode?.toString() ?? e.type.name)
      : e.runtimeType.toString();
  return switch (code) {
    'UPLOAD_NOT_FOUND' => t(
      'Phiên gửi đã hết hạn. Chọn lại tệp để gửi.',
      'Upload expired. Select the file again.',
    ),
    'FILE_NOT_FOUND' => t(
      'Thư mục đích không còn khả dụng',
      'Destination unavailable',
    ),
    _ when e is StateError && e.message == 'SOURCE_CHANGED' => t(
      'Tệp nguồn đã thay đổi kích thước',
      'Source size changed',
    ),
    'ALREADY_EXISTS' => t(
      'Tên đã tồn tại. Hãy chọn tên hoặc thư mục khác.',
      'Already exists. Choose another name or folder.',
    ),
    'INVALID_PATH' || 'INVALID_REQUEST' => t(
      'Tên không hợp lệ trên Windows',
      'Invalid Windows name',
    ),
    'INSUFFICIENT_STORAGE' => t(
      'USB không đủ chỗ trống',
      'Insufficient USB space',
    ),
    'FILE_TOO_LARGE' => t(
      'Tệp vượt giới hạn FAT32',
      'File exceeds FAT32 limit',
    ),
    'WRITE_DENIED' || 'PERMISSION_DENIED' => t(
      'Kiểm tra quyền ghi trên Windows',
      'Check write permission on Windows',
    ),
    'USB_NOT_CONNECTED' => t('USB đã bị rút', 'USB removed'),
    'CHECKSUM_MISMATCH' => t(
      'Dữ liệu không khớp. Hãy gửi lại.',
      'Checksum mismatch. Try again.',
    ),
    _ when e.toString().startsWith('PlatformException') => t(
      'Không thể đọc nguồn hoặc chạy dịch vụ nền',
      'Cannot read source or start background service',
    ),
    _ => t(
      'Gián đoạn ($diagnostic). Kiểm tra thư mục đích trước khi thử lại.',
      'Interrupted ($diagnostic). Check the destination before retrying.',
    ),
  };
}
