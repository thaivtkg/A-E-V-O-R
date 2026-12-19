import 'package:flutter_test/flutter_test.dart';
import 'package:aevor/services/link.dart';
import 'package:aevor/services/queue.dart';

void main() {
  test('local addresses only', () {
    expect(lan('192.168.1.3'), isTrue);
    expect(lan('172.31.0.2'), isTrue);
    expect(lan('8.8.8.8'), isFalse);
    expect(lan('example.com'), isFalse);
  });
  test(
    'invalid QR rejected',
    () => expect(() => parseQr('{"v":1}'), throwsFormatException),
  );
  test('range never appends full or mismatched body', () {
    expect(validRange(12, 20, 200, null, 20), isFalse);
    expect(validRange(12, 20, 206, 'bytes 11-19/20', 8), isFalse);
    expect(validRange(12, 20, 206, 'bytes 12-19/20', 7), isFalse);
    expect(validRange(12, 20, 206, 'bytes 12-19/20', 8), isTrue);
    expect(validRange(0, 0, 200, null, 0), isTrue);
  });
  test('safe nested names', () {
    for (final s in ['../evil', '..', '/data', 'a\\b']) {
      expect(() => safeName(s), throwsFormatException);
    }
    expect(safeName('ảnh hè.jpg'), 'ảnh hè.jpg');
  });
}
