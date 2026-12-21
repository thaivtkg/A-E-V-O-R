import 'dart:async';

import 'package:aevor/providers/session.dart';
import 'package:aevor/services/link.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('one failed status poll keeps the drive and recovers', () async {
    final session = Session();
    final api = Link('127.0.0.1', 47431, '1' * 64);
    session.config['pc'] = {'id': 'pc'};
    session.link = api;
    final drive = <String, dynamic>{'id': 'usb', 'shared': true};
    session.drives = [drive];
    var requests = 0;
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (++requests == 1) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.receiveTimeout,
              ),
            );
          } else {
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'paused': false,
                  'drives': [drive],
                },
              ),
            );
          }
        },
      ),
    );
    try {
      await session.refresh();
      expect(session.link, same(api));
      expect(session.drives, [drive]);
      final recovered = Completer<void>();
      session.addListener(() {
        if (session.state == 'ready' && !recovered.isCompleted) {
          recovered.complete();
        }
      });
      await recovered.future.timeout(const Duration(seconds: 5));
      expect(requests, 2);
      expect(session.state, 'ready');
    } finally {
      session.dispose();
    }
  });

  test('backgrounding pauses event retries and resuming refreshes', () async {
    final session = Session();
    final api = _TrackingLink();
    session.initialized = true;
    session.config['pc'] = {'id': 'pc'};
    session.link = api;
    var requests = 0;
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          handler.resolve(
            Response(
              requestOptions: options,
              data: {'paused': false, 'drives': <Map<String, dynamic>>[]},
            ),
          );
        },
      ),
    );
    try {
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(session.foreground, isFalse);
      expect(api.disconnectCalls, 1);
      session.retryEvents(api);
      expect(session.eventsRetry, isNull);
      session.schedule();
      expect(session.retry, isNull);

      session.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(session.foreground, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(requests, greaterThanOrEqualTo(1));
      expect(api.listenCalls, 1);
      expect(session.link, same(api));

      // While picking files to upload, backgrounding must not disconnect.
      session.picking = true;
      session.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(session.foreground, isTrue);
      expect(api.disconnectCalls, 1);
      session.picking = false;
    } finally {
      session.dispose();
    }
  });
}

class _TrackingLink extends Link {
  _TrackingLink() : super('127.0.0.1', 47431, '1' * 64);

  int listenCalls = 0;
  int disconnectCalls = 0;

  @override
  void disconnectEvents() {
    disconnectCalls++;
    super.disconnectEvents();
  }

  @override
  Future<void> listen(void Function(String) event, void Function() lost) async {
    listenCalls++;
  }
}
