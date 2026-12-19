import 'package:aevor/services/link.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'A transient 503 on a later page recovers with the original filter and offset',
    () async {
      final api = Link('127.0.0.1', 47431, '1' * 64);
      addTearDown(api.close);
      var first = true;
      api.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            if (first) {
              first = false;
              h.reject(
                DioException(
                  requestOptions: o,
                  type: DioExceptionType.badResponse,
                  response: Response(requestOptions: o, statusCode: 503),
                ),
              );
            } else if (o.queryParameters['offset'] == 100 &&
                o.queryParameters['path'] == 'Đồ án' &&
                o.queryParameters['q'] == 'ảnh') {
              h.resolve(
                Response(
                  requestOptions: o,
                  data: <String, dynamic>{'items': [], 'total': 100},
                ),
              );
            } else {
              h.reject(DioException(requestOptions: o));
            }
          },
        ),
      );
      final page = await api.files('a', 'Đồ án', offset: 100, q: 'ảnh');
      expect(page['total'], 100);
    },
  );
  test('Do not retry access denied', () async {
    final api = Link('127.0.0.1', 47431, '1' * 64);
    addTearDown(api.close);
    int count = 0;
    api.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          count++;
          h.reject(
            DioException(
              requestOptions: o,
              type: DioExceptionType.badResponse,
              response: Response(requestOptions: o, statusCode: 403),
            ),
          );
        },
      ),
    );
    await expectLater(api.files('a', ''), throwsA(isA<DioException>()));
    expect(count, 1);
  });
}
