import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/session.dart';
import '../services/queue.dart';
import '../services/link.dart';

String bytes(num n) {
  int i = 0;
  while (n >= 1024 && i < 4) {
    n /= 1024;
    i++;
  }
  return "${n.toStringAsFixed(i == 0 ? 0 : 1)} ${['B', 'KiB', 'MiB', 'GiB', 'TiB'][i]}";
}

class Library extends StatefulWidget {
  final Session s;
  const Library({super.key, required this.s});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  String q = '';
  bool alpha = false;
  @override
  Widget build(BuildContext context) {
    final t = widget.s.tr;
    final queue = widget.s.downloads;
    return ListenableBuilder(
      listenable: queue,
      builder: (_, _) {
        final jobs = queue.jobs
            .where((j) => j['name'].toString().toLowerCase().contains(q))
            .toList();
        if (alpha) jobs.sort((a, b) => a['name'].compareTo(b['name']));
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                onChanged: (v) => setState(() => q = v.toLowerCase()),
                decoration: InputDecoration(
                  hintText: t('Tìm trong thư viện', 'Search library'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: Icon(alpha ? Icons.sort_by_alpha : Icons.history),
                    onPressed: () => setState(() => alpha = !alpha),
                  ),
                ),
              ),
            ),
            if (queue.warning != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  queue.warning == 'BACKGROUND_TIMEOUT'
                      ? t(
                          'Android đã giới hạn thời gian chạy nền. Chọn Tiếp tục để tải lại.',
                          'Background time limit reached. Tap Resume to continue.',
                        )
                      : t(
                          'Hãy giữ Aevor mở để tiếp tục tải.',
                          'Keep Aevor open to continue.',
                        ),
                ),
              ),
            if (jobs.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      Icons.offline_pin_outlined,
                      size: 48,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      q.isEmpty
                          ? t(
                              'Thư viện ngoại tuyến đang trống',
                              'Offline library is empty',
                            )
                          : t('Không có kết quả', 'No results'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (q.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          t(
                            'Tập tin đã tải vẫn dùng được khi máy tính tắt.',
                            'Downloaded files remain available when your PC is off.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: jobs.length,
                itemBuilder: (_, i) => row(queue, jobs[i]),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget row(Queue queue, Json j) {
    final t = widget.s.tr;
    final String state = j['state'];
    final done = state == 'done';
    final labels = {
      'done': t('Ngoại tuyến', 'Offline'),
      'waiting': t('Chờ kết nối USB / lượt tải', 'Waiting for USB or slot'),
      'paused': t('Tạm dừng', 'Paused'),
      'storage': t('Kiểm tra bộ nhớ', 'Check storage'),
      'changed': t('Nguồn đã đổi · Tải lại', 'Source changed · Restart'),
      'denied': t('Không có quyền', 'Denied'),
      'missing': t('Không tìm thấy · Thử lại', 'Missing · Retry'),
      'error': t('Lỗi tải xuống', 'Transfer failed'),
    };
    final int n = j['bytes'] ?? 0, total = j['size'], speed = j['speed'] ?? 0;
    Future<void> action(String op) async {
      try {
        if (op == 'delete') {
          final yes = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(t('Xóa bản trên điện thoại?', 'Delete local copy?')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(t('Xóa', 'Delete')),
                ),
              ],
            ),
          );
          if (yes != true) return;
        }
        if (['open', 'share', 'media', 'export'].contains(op)) {
          final String file = j['dest'];
          if (op == 'open' &&
              file.toLowerCase().endsWith('.txt') &&
              j['size'] <= 1048576) {
            final data = await File(file).readAsBytes();
            if (!mounted) return;
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: Text(j['name'])),
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: SelectableText(
                      utf8.decode(data, allowMalformed: true),
                    ),
                  ),
                ),
              ),
            );
          } else {
            final saved = await native.invokeMethod(op, file);
            if (saved == true && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(t('Đã lưu bản sao', 'Copy saved'))),
              );
            }
          }
        } else {
          await queue.command(j, op);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                "${t('Không thể xử lý tập tin', 'File action failed')} · ${e is PlatformException ? e.message : e.runtimeType}",
              ),
            ),
          );
        }
      }
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: ListTile(
        onTap: done ? () => action('open') : null,
        leading: Icon(done ? Icons.offline_pin_outlined : Icons.downloading),
        title: Text(j['name'], maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("${done ? '' : '${bytes(n)} / '}${bytes(total)}"),
            Text(
              labels[state] ??
                  "${bytes(speed)}/s   ·   ${speed == 0 ? '—' : (total - n) ~/ speed} s",
            ),
            if (!done)
              LinearProgressIndicator(value: total == 0 ? 0 : n / total),
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: action,
          itemBuilder: (_) => [
            for (final e
                in (done
                        ? {
                            'open': t('Mở', 'Open'),
                            'share': t('Chia sẻ', 'Share'),
                            'export': t('Lưu vào…', 'Save as…'),
                            'media': t(
                              'Sao chép vào Downloads',
                              'Copy to Downloads',
                            ),
                            'delete': t('Xóa', 'Delete'),
                          }
                        : {
                            if (state == 'running' || state == 'waiting')
                              'paused': t('Tạm dừng', 'Pause')
                            else
                              'waiting': t(
                                'Tiếp tục / thử lại',
                                'Resume / retry',
                              ),
                            'cancel': t('Hủy', 'Cancel'),
                          })
                    .entries)
              PopupMenuItem(value: e.key, child: Text(e.value)),
          ],
        ),
      ),
    );
  }
}
