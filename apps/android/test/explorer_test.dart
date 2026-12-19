import 'package:aevor/providers/session.dart';
import 'package:aevor/screens/explorer.dart';
import 'package:aevor/services/link.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Opening a drive displays its root immediately and distinguishes denied access',
    (tester) async {
      final s = Session();
      final api = Link('127.0.0.1', 47431, '0' * 64);
      s.link = api;
      addTearDown(s.dispose);
      var deny = false;
      api.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            if (deny) {
              h.reject(
                DioException(
                  requestOptions: o,
                  type: DioExceptionType.badResponse,
                  response: Response(
                    requestOptions: o,
                    statusCode: 403,
                    data: {'detail': 'PERMISSION_DENIED'},
                  ),
                ),
              );
              return;
            }
            h.resolve(
              Response(
                requestOptions: o,
                data: <String, dynamic>{
                  'items': [
                    {
                      'name': 'Bài tập',
                      'path': 'Bài tập',
                      'size': 0,
                      'dir': true,
                      'modified': 1,
                    },
                  ],
                  'total': 1,
                },
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Explorer(
              s: s,
              id: 'qa',
              revision: 1,
              active: true,
              back: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bài tập'), findsOneWidget);
      deny = true;
      await tester.tap(find.text('Bài tập'));
      await tester.pumpAndSettle();
      expect(find.textContaining('quyền'), findsOneWidget);
    },
  );
}
