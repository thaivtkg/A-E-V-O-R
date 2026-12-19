import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/session.dart';
import '../services/queue.dart' show native;
import '../services/upload.dart';

String uploadError(Object e, Session s) {
  final t = s.tr;
  final data = e is DioException ? e.response?.data : null;
  final code = data is Map ? data['detail'] : null;
  final diagnostic = e is DioException
      ? (e.response?.statusCode?.toString() ?? e.type.name)
      : e.runtimeType.toString();
  return switch (code) {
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
    _ when e is PlatformException => t(
      'Không thể đọc nguồn hoặc chạy dịch vụ nền',
      'Cannot read source or start background service',
    ),
    _ => t(
      'Gián đoạn ($diagnostic). Kiểm tra thư mục đích trước khi thử lại.',
      'Interrupted ($diagnostic). Check the destination before retrying.',
    ),
  };
}

Future<void> addToDrive(
  BuildContext context,
  Session s,
  String drive,
  String path,
) async {
  final t = s.tr;
  final api = s.link;
  if (api == null || s.upload != null) return;
  final messenger = ScaffoldMessenger.of(context);
  final name =
      s.drives.where((d) => d['id'] == drive).firstOrNull?['name'] ?? 'USB';
  bool writable() =>
      s.link == api &&
      s.drives.any((d) => d['id'] == drive && d['writable'] == true);
  final action = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: ListenableBuilder(
          listenable: s,
          builder: (ctx, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(t('Thêm vào $name', 'Add to $name')),
                subtitle: Text('/$path'),
              ),
              if (!writable()) ...[
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: Text(
                    t('USB đang ở chế độ chỉ đọc', 'This drive is read-only'),
                  ),
                  subtitle: Text(
                    t(
                      'Trên Windows, mở Aevor → Thiết bị USB → $name. Bật “Cho phép thêm tệp và thư mục” cạnh tên điện thoại này.',
                      'On Windows, open Aevor → USB devices → $name. Enable “Allow new files and folders” next to this phone.',
                    ),
                  ),
                ),
                _CheckAccess(session: s),
              ] else
                for (final option in [
                  (0, Icons.upload_file, t('Gửi tập tin', 'Send files')),
                  (
                    1,
                    Icons.photo_library_outlined,
                    t('Ảnh và video', 'Photos and videos'),
                  ),
                  (
                    2,
                    Icons.create_new_folder_outlined,
                    t('Tạo thư mục', 'New folder'),
                  ),
                ])
                  ListTile(
                    leading: Icon(option.$2),
                    title: Text(option.$3),
                    onTap: () => Navigator.pop(ctx, option.$1),
                  ),
            ],
          ),
        ),
      ),
    ),
  );
  if (action == null || !context.mounted || s.upload != null || !writable()) {
    return;
  }
  final job = Upload(api, drive, path);
  s.upload = job;
  var sent = 0;
  void message(String text) {
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  try {
    if (action == 2) {
      var input = '';
      final folder = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('Tạo thư mục', 'New folder')),
          content: TextField(
            autofocus: true,
            maxLength: 255,
            onChanged: (value) => input = value,
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('Hủy', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop<String>(ctx, input),
              child: Text(t('Tạo', 'Create')),
            ),
          ],
        ),
      );
      if (folder == null || folder.isEmpty) return;
      await job.folder(folder);
      message(t('Đã tạo thư mục', 'Folder created'));
      return;
    }
    final uris = await native.invokeListMethod<String>(
      'pickUpload',
      action == 1,
    );
    if (uris == null || uris.isEmpty || !context.mounted || api != s.link) {
      return;
    }
    await native.invokeMethod('uploadBusy', true);
    final status = ValueNotifier<(String, double)>(('', 0));
    if (!context.mounted) {
      await native.invokeMethod('uploadBusy', false);
      status.dispose();
      return;
    }
    final nav = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(t('Gửi vào $name', 'Sending to $name')),
          content: ValueListenableBuilder(
            valueListenable: status,
            builder: (_, value, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value.$1, maxLines: 3, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 16),
                LinearProgressIndicator(value: value.$2),
                Text('${(value.$2 * 100).floor()}%'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => job.cancel.cancel(),
              child: Text(t('Hủy gửi', 'Cancel upload')),
            ),
          ],
        ),
      ),
    );
    unawaited(nav.push(route));
    try {
      for (final uri in uris) {
        if (job.cancel.isCancelled) break;
        final info = (await native.invokeMapMethod<String, dynamic>(
          'sourceOpen',
          uri,
        ))!;
        try {
          final String file = info['name'];
          final int size = info['size'];
          final label = '${sent + 1}/${uris.length}  ·  $file';
          status.value = (label, 0);
          await job.send(file, size, readSource(), (offset) {
            final fraction = size == 0 ? 1.0 : offset / size;
            status.value = (label, fraction);
            unawaited(
              native
                  .invokeMethod<void>('progress', (fraction * 100).floor())
                  .catchError((Object e) {
                    debugPrint('Notification unavailable');
                  }),
            );
          });
          sent++;
        } finally {
          await native.invokeMethod('sourceClose');
        }
      }
      message(t('Đã gửi $sent tập tin', 'Sent $sent files'));
    } finally {
      if (route.isActive) nav.removeRoute(route);
      await native.invokeMethod('uploadBusy', false);
      status.dispose();
    }
  } catch (e, stack) {
    debugPrint(
      'Transfer failed: ${e.runtimeType} ${stack.toString().split("\n").take(3).join(" ")}',
    );
    final reason = job.cancel.isCancelled
        ? t('Đã hủy', 'Cancelled')
        : uploadError(e, s);
    message("${t('Đã gửi $sent', 'Sent $sent')} · $reason");
  } finally {
    s.upload = null;
    await s.refresh();
  }
}

Stream<Uint8List> readSource() async* {
  while (true) {
    final chunk = (await native.invokeMethod<Uint8List>('sourceRead'))!;
    if (chunk.isEmpty) return;
    yield chunk;
  }
}

class _CheckAccess extends StatefulWidget {
  final Session session;
  const _CheckAccess({required this.session});
  @override
  State<_CheckAccess> createState() => _CheckAccessState();
}

class _CheckAccessState extends State<_CheckAccess> {
  bool busy = false, checked = false;
  Future<void> refresh() async {
    setState(() {
      busy = true;
      checked = false;
    });
    try {
      await widget.session.refresh();
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          checked = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.session.tr;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (checked)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                t(
                  'Chưa nhận được quyền thêm tệp',
                  'Write access not yet confirmed',
                ),
              ),
            ),
          FilledButton.icon(
            onPressed: busy ? null : refresh,
            icon: const Icon(Icons.refresh),
            label: Text(
              busy
                  ? t('Đang kiểm tra…', 'Checking…')
                  : t('Kiểm tra lại quyền', 'Check access again'),
            ),
          ),
        ],
      ),
    );
  }
}
