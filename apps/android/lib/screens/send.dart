import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../providers/session.dart';
import '../services/queue.dart' show native;
import '../services/upload.dart';

String uploadError(Object e, Session s) => uploadErrorMessage(e, s.tr);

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
  void message(String text) {
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  if (action == 2) {
    final job = Upload(api, drive, path);
    s.upload = job;
    try {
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
    } catch (e) {
      message(uploadError(e, s));
    } finally {
      s.upload = null;
      await s.refresh();
    }
    return;
  }

  List<String>? uris;
  s.picking = true;
  try {
    uris = await native.invokeListMethod<String>('pickUpload', action == 1);
  } finally {
    s.picking = false;
  }
  if (uris == null || uris.isEmpty || api != s.link) {
    return;
  }
  unawaited(
    s.startUpload(
      api: api,
      drive: drive,
      driveName: name,
      path: path,
      uris: uris,
    ),
  );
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
