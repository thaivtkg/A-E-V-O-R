import 'dart:typed_data';
import 'package:aevor/providers/session.dart';
import 'package:aevor/screens/explorer.dart';
import 'package:aevor/services/link.dart';
import 'package:aevor/services/upload.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('The current device needs a write grant for Add to USB', (
    tester,
  ) async {
    final s = Session();
    final api = Link('127.0.0.1', 47431, '0' * 64);
    s.link = api;
    s.config['pc'] = {'id': 'test'};
    String? created;
    addTearDown(s.dispose);
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          if (o.path == 'folders') created = o.data['name'];
          h.resolve(
            Response(
              requestOptions: o,
              data: <String, dynamic>{
                'items': [],
                'total': 0,
                'drives': s.drives,
                'paused': false,
              },
            ),
          );
        },
      ),
    );
    for (final grant in [false, true]) {
      s.drives = [
        {'id': 'usb', 'shared': true, 'name': 'QA', 'writable': grant},
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Explorer(
              s: s,
              id: 'usb',
              revision: grant ? 2 : 1,
              active: true,
              back: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Thêm vào USB'), findsOneWidget);
      expect(find.text('QA'), findsOneWidget);
      expect(find.text('Chỉ đọc'), grant ? findsNothing : findsOneWidget);
      if (!grant) {
        await tester.tap(find.byTooltip('Thêm vào USB'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Cho phép thêm tệp và thư mục'),
          findsOneWidget,
        );
        expect(find.text('Gửi tập tin'), findsNothing);
        await tester.tap(find.text('Kiểm tra lại quyền'));
        await tester.pumpAndSettle();
        expect(find.text('Chưa nhận được quyền thêm tệp'), findsOneWidget);
        expect(created, isNull);
        s.drives.first['writable'] = true;
        await tester.tap(find.text('Kiểm tra lại quyền'));
        await tester.pumpAndSettle();
        expect(find.text('Gửi tập tin'), findsOneWidget);
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
      }
    }
    await tester.tap(find.byTooltip('Thêm vào USB'));
    await tester.pumpAndSettle();
    expect(find.text('Gửi tập tin'), findsOneWidget);
    expect(find.text('Tạo thư mục'), findsOneWidget);
    await tester.tap(find.text('Tạo thư mục'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'QA040');
    await tester.tap(find.text('Tạo'));
    await tester.pumpAndSettle();
    expect(created, 'QA040');
  });

  test('A changed source cancels the upload before completion', () async {
    final api = Link('127.0.0.1', 47431, '0' * 64);
    addTearDown(api.close);
    final methods = <String>[];
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          methods.add(o.method);
          h.resolve(
            Response(requestOptions: o, data: {'id': 'test', 'offset': 1}),
          );
        },
      ),
    );
    final job = Upload(api, 'test', '');
    await expectLater(
      job.send('short', 2, Stream.value(Uint8List(1)), (_) {}),
      throwsStateError,
    );
    expect(methods, ['POST', 'PUT', 'DELETE']);
  });
}
