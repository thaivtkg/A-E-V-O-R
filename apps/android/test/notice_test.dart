import 'package:aevor/services/queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Direction, retry and large counters stay independent', () {
    final down = transferNotice(
      upload: false,
      english: false,
      name: 'Dữ liệu.bin',
      count: 1,
      offset: 3 << 30,
      total: 4 << 30,
    );
    final up = transferNotice(
      upload: true,
      english: false,
      name: 'video.bin',
      count: 1,
      offset: 1 << 30,
      total: 4 << 30,
      retry: true,
    );
    expect(down['title'], 'Tải xuống · 75%');
    expect(down['text'], contains('Dữ liệu.bin'));
    expect(up['title'], 'Gửi lên USB · Đang kết nối lại · 25%');
    expect(up['text'], contains('1024.0 MiB'));
  });
  test('Empty files and completed batches', () {
    final result = transferNotice(
      upload: true,
      english: true,
      name: '',
      count: 2,
      offset: 0,
      total: 0,
      finished: true,
    );
    expect(result['text'], '2 files');
    expect(result['title'], 'Upload · Complete');
    expect(result['finished'], isTrue);
  });
}
