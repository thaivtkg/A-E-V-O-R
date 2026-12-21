import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

typedef Json = Map<String, dynamic>;
bool lan(String host) {
  final a = InternetAddress.tryParse(host)?.rawAddress;
  return a != null &&
      a.length == 4 &&
      (host == "127.0.0.1" ||
          a[0] == 10 ||
          a[0] == 192 && a[1] == 168 ||
          a[0] == 172 && a[1] >= 16 && a[1] < 32 ||
          a[0] == 169 && a[1] == 254);
}

Json parseQr(String raw) {
  final data = jsonDecode(raw) as Json;
  if (data['v'] != 1 ||
      data['fp'] is! String ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch(data['fp']) ||
      data['id'] != data['fp'].substring(0, 24) ||
      data['code'] is! String ||
      data['ips'] is! List) {
    throw const FormatException('UNSUPPORTED_PROTOCOL');
  }
  return data;
}

class Link {
  final String ip, fp;
  final int port;
  final Dio dio;
  late final HttpClient client;
  WebSocket? ws;
  int _wsGeneration = 0;
  bool _closed = false;
  Link(this.ip, this.port, this.fp)
    : dio = Dio(
        BaseOptions(
          baseUrl: 'https://$ip:$port/api/v1/',
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 15),
          followRedirects: false,
        ),
      ) {
    if (!lan(ip) || port < 1 || port > 65535) {
      throw const FormatException('INVALID_ADDRESS');
    }
    client = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = false
      // Retire idle sockets before the desktop's five-second keep-alive.
      ..idleTimeout = const Duration(seconds: 3)
      ..connectionTimeout = const Duration(seconds: 4)
      ..badCertificateCallback = (cert, host, p) =>
          host == ip && p == port && pin(cert);
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => client,
      validateCertificate: (cert, host, p) =>
          cert != null && host == ip && p == port && pin(cert),
    );
  }
  bool pin(X509Certificate cert) =>
      sha256.convert(cert.der).toString() == fp &&
      cert.startValidity.isBefore(DateTime.now()) &&
      cert.endValidity.isAfter(DateTime.now());
  Future<void> verify(Json profile) async {
    final info = (await dio.get('health')).data;
    if (info['id'] != profile['id'] || info['v'] != 1) {
      throw const FormatException('UNSUPPORTED_PROTOCOL');
    }
    if (profile['code'] != null) {
      final response = await dio.post(
        'pair',
        data: {'name': Platform.localHostname, 'code': profile['code']},
      );
      profile['token'] = response.data['token'];
      profile.remove('code');
    }
    dio.options.headers['Authorization'] = 'Bearer ${profile['token']}';
  }

  void disconnectEvents() {
    _wsGeneration++;
    final current = ws;
    ws = null;
    if (current != null) {
      unawaited(current.close().catchError((Object _) {}));
    }
  }

  Future<void> listen(void Function(String) event, void Function() lost) async {
    disconnectEvents();
    final generation = _wsGeneration;
    final auth = dio.options.headers['Authorization'];
    final opening = WebSocket.connect(
      'wss://$ip:$port/api/v1/events',
      customClient: client,
      headers: {'Authorization': ?auth},
    );
    final socket = await opening.timeout(
      const Duration(seconds: 7),
      onTimeout: () {
        unawaited(
          opening
              .then<void>((lateSocket) async {
                await lateSocket.close();
              })
              .catchError((Object _) {}),
        );
        throw TimeoutException('Aevor WebSocket handshake');
      },
    );
    if (_closed || generation != _wsGeneration) {
      await socket.close();
      return;
    }
    ws = socket;
    socket.pingInterval = const Duration(seconds: 25);
    socket.listen(
      (e) {
        if (generation != _wsGeneration) return;
        event(jsonDecode(e)['type']);
      },
      onDone: () {
        if (ws == socket) ws = null;
        if (!_closed && generation == _wsGeneration) lost();
      },
      onError: (_) {
        if (ws == socket) ws = null;
        if (!_closed && generation == _wsGeneration) lost();
      },
      cancelOnError: true,
    );
  }

  Future<Json> files(
    String drive,
    String path, {
    int offset = 0,
    String q = '',
    String sort = 'name',
    CancelToken? cancel,
  }) async {
    final query = {
      'drive': drive,
      'path': path,
      'offset': offset,
      'q': q,
      'sort': sort,
    };
    for (int attempt = 0; ; attempt++) {
      try {
        return (await dio.get<Json>(
          'files',
          queryParameters: query,
          cancelToken: cancel,
        )).data!;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        final transient =
            const [408, 502, 503, 504].contains(code) ||
            const [
              DioExceptionType.connectionTimeout,
              DioExceptionType.receiveTimeout,
              DioExceptionType.connectionError,
            ].contains(e.type) ||
            e.error is SocketException ||
            e.error is HttpException;
        if (!transient || attempt >= 2 || cancel?.isCancelled == true) rethrow;
        await Future<void>.delayed(
          Duration(milliseconds: 250 * (1 << attempt)),
        );
      }
    }
  }

  void close() {
    _closed = true;
    disconnectEvents();
    dio.close(force: true);
    client.close(force: true);
  }
}
