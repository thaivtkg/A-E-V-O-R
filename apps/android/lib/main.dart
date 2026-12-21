import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'providers/session.dart';
import 'services/link.dart';
import 'screens/explorer.dart';
import 'screens/library.dart';

void main() {
  runApp(const ProviderScope(child: Aevor()));
}

class Aevor extends ConsumerStatefulWidget {
  const Aevor({super.key});
  @override
  ConsumerState<Aevor> createState() => _AevorState();
}

class _AevorState extends ConsumerState<Aevor> {
  int tab = 0;
  String? drive;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(sessionProvider).start();
    });
  }

  ThemeData theme(bool dark) {
    final colors =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff8b8df8),
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: Color(dark ? 0xffa5b4fc : 0xff5154bc),
          surface: Color(dark ? 0xff151822 : 0xffffffff),
          outlineVariant: Color(dark ? 0xff292e3c : 0xffdedfed),
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: Color(dark ? 0xff0c0e14 : 0xfff4f5fb),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Color(dark ? 0xff0c0e14 : 0xfff4f5fb),
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.primaryContainer,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.outlineVariant),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final t = s.tr;
    final labels = [
      t('Tổng quan', 'Home'),
      t('Tập tin', 'Files'),
      t('Đã tải xuống', 'Downloads'),
      t('Cài đặt', 'Settings'),
    ];
    final icons = [
      Icons.dashboard_outlined,
      Icons.folder_outlined,
      Icons.download_outlined,
      Icons.tune,
    ];
    final id = s.drives.any((d) => d['id'] == drive && d['shared'])
        ? drive
        : null;
    return MaterialApp(
      title: 'Aevor',
      debugShowCheckedModeBanner: false,
      theme: theme(false),
      darkTheme: theme(true),
      themeMode: [
        ThemeMode.dark,
        ThemeMode.light,
        ThemeMode.system,
      ][s.config['theme'] ?? 0],
      home: Builder(
        builder: (ctx) {
          return Scaffold(
            appBar: AppBar(
              title: tab == 0
                  ? Row(
                      children: [
                        Image.asset('assets/aevor.png', height: 36),
                        const SizedBox(width: 12),
                        const Text(
                          'AEVOR',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 3.5,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      labels[tab],
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
              actions: [
                if (tab < 2)
                  IconButton(
                    onPressed: s.connecting
                        ? null
                        : () {
                            if (s.link == null) {
                              s.search();
                            } else {
                              s.refresh();
                            }
                          },
                    icon: const Icon(Icons.refresh),
                  ),
                if (tab == 0)
                  IconButton(
                    onPressed: () => scan(ctx, s),
                    icon: const Icon(Icons.qr_code_scanner),
                  ),
              ],
            ),
            body: SafeArea(
              child: !s.initialized
                  ? Center(
                      child: s.state == 'error'
                          ? Text(
                              t('Không thể mở bộ nhớ', 'Storage unavailable'),
                            )
                          : const SizedBox(
                              width: 126,
                              child: LinearProgressIndicator(),
                            ),
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: IndexedStack(
                            index: tab,
                            children: [
                              overview(ctx, s, false),
                              if (id == null)
                                overview(ctx, s, true)
                              else
                                Explorer(
                                  key: ValueKey(id),
                                  s: s,
                                  id: id,
                                  revision: s.revision,
                                  back: () => setState(() => drive = null),
                                  active: tab == 1,
                                ),
                              Library(s: s),
                              settings(ctx, s),
                            ],
                          ),
                        ),
                        if (s.uploading || s.uploadNotice != null)
                          _uploadBanner(ctx, s),
                      ],
                    ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() {
                if (tab == 1 && i == 1) drive = null;
                tab = i;
              }),
              destinations: [
                for (int i = 0; i < 4; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _uploadBanner(BuildContext ctx, Session s) {
    final colors = Theme.of(ctx).colorScheme;
    final t = s.tr;
    if (s.uploading) {
      final index = (s.uploadDone + 1).clamp(1, s.uploadTotal);
      final percent = (s.uploadProgress * 100).floor();
      final file = s.uploadFile ?? '';
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.upload_rounded, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.uploadRetrying
                        ? "${t('Đang kết nối lại', 'Reconnecting')} · $percent%"
                        : '$percent% · ${t('Đang gửi', 'Sending')} $index/${s.uploadTotal} · $file',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: s.cancelUpload,
                  child: Text(t('Hủy', 'Cancel')),
                ),
              ],
            ),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: s.uploadProgress),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: s.uploadNoticeError
            ? colors.errorContainer
            : colors.primaryContainer,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(
            s.uploadNoticeError
                ? Icons.error_outline
                : Icons.check_circle_outline,
            size: 18,
            color: s.uploadNoticeError
                ? colors.onErrorContainer
                : colors.onPrimaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              s.uploadNotice ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: s.uploadNoticeError
                    ? colors.onErrorContainer
                    : colors.onPrimaryContainer,
              ),
            ),
          ),
          IconButton(
            onPressed: s.dismissUploadNotice,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }

  Future<void> scan(BuildContext ctx, Session s) async {
    bool read = false;
    final code = await Navigator.push<String>(
      ctx,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(s.tr('Quét mã Aevor', 'Scan Aevor QR'))),
          body: MobileScanner(
            onDetect: (capture) {
              final raw = capture.barcodes.firstOrNull?.rawValue;
              if (!read && raw != null) {
                read = true;
                Navigator.pop(context, raw);
              }
            },
          ),
        ),
      ),
    );
    if (code == null) return;
    try {
      await s.connect(parseQr(code));
    } catch (_) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(content: Text(s.tr('Không thể ghép nối', 'Pairing failed'))),
        );
      }
    }
  }

  Widget overview(BuildContext ctx, Session s, bool files) {
    final t = s.tr;
    final state =
        {
          'search': t('Đang tìm máy tính…', 'Searching…'),
          'unpaired': t('Chưa ghép nối', 'Not paired'),
          'waiting': t(
            'Đã kết nối · Đang chờ USB',
            'Connected · Waiting for USB',
          ),
          'removed': t('Đã rút USB', 'USB removed'),
          'ready': t('USB sẵn sàng', 'USB ready'),
          'private': t('Cần cấp quyền trên máy tính', 'Allow access on PC'),
          'offline': t('Máy tính ngoại tuyến', 'PC offline'),
          'denied': t(
            'Quyền bị từ chối · Quét mã mới',
            'Access denied · Scan new QR',
          ),
          'paused': t('Đã tạm dừng chia sẻ', 'Sharing paused'),
          'network': t('Mất mạng nội bộ', 'Network unavailable'),
          'pin': t('Sai chứng chỉ', 'Certificate mismatch'),
          'protocol': t('Sai phiên bản', 'Incompatible version'),
        }[s.state] ??
        s.state;
    final theme = Theme.of(ctx);
    final color = theme.colorScheme.primary;
    final online = s.link != null && !s.connecting;
    Widget badge(IconData icon) => Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: color),
    );
    Widget section(String name) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 23, 6, 8),
      child: Text(
        name,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return RefreshIndicator(
      onRefresh: s.link == null ? s.search : s.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      badge(Icons.desktop_windows_rounded),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.profile?['name'] ??
                                  t('Máy tính của bạn', 'Your computer'),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: online
                                      ? const Color(0xff34d399)
                                      : color,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    state,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (s.connecting)
                    const LinearProgressIndicator()
                  else if (online)
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t(
                              'Kết nối LAN đã mã hóa',
                              'Encrypted LAN connection',
                            ),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    Text(
                      t(
                        'Mở Aevor trên Windows, chọn Ghép nối điện thoại rồi quét mã trên màn hình.',
                        'Open Aevor on Windows, select Pair phone and scan the code.',
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      onPressed: () => scan(ctx, s),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(t('Quét mã ghép nối', 'Scan pairing QR')),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!online) ...[
            if (s.peers.isNotEmpty)
              section(t('Tìm thấy gần đây', 'Recently discovered')),
            for (final p in s.peers.values)
              ListTile(
                leading: const Icon(Icons.computer),
                title: Text(p['name'] ?? p['ip']),
                subtitle: Text(t('Chưa xác thực', 'Unverified')),
              ),
            ExpansionTile(
              leading: const Icon(Icons.help_outline_rounded),
              title: Text(t('Không tìm thấy máy tính?', 'PC not found?')),
              childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              children: [
                Text(
                  t(
                    'Kiểm tra mạng riêng, Firewall TCP 47431, UDP 5353 và AP Isolation. Bạn có thể nhập địa chỉ dự phòng trong Cài đặt.',
                    'Check Private network, firewall TCP 47431, UDP 5353 and AP isolation. Try the fallback address in Settings.',
                  ),
                ),
              ],
            ),
          ] else ...[
            section(t('Ổ lưu trữ', 'Storage')),
            if (s.drives.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
                  child: Column(
                    children: [
                      badge(Icons.usb_rounded),
                      const SizedBox(height: 16),
                      Text(
                        t(
                          'Cắm USB vào máy tính và cấp quyền đọc để xem tập tin.',
                          'Connect USB storage to your PC and allow reading.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            for (final d in s.drives)
              Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: !d['shared']
                      ? null
                      : () => setState(() {
                          drive = d['id'];
                          tab = 1;
                        }),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            badge(Icons.usb_rounded),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d['name'],
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  Text(
                                    "${d['fs']}   ·   ${d['writable'] == true
                                        ? t('Đọc và thêm', 'Read and add')
                                        : d['shared']
                                        ? t('Chỉ đọc', 'Read only')
                                        : t('Chưa chia sẻ', 'Private')}",
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              d['shared']
                                  ? Icons.chevron_right
                                  : Icons.lock_outline,
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        LinearProgressIndicator(
                          minHeight: 7,
                          value: d['total'] == 0
                              ? 0
                              : 1.0 - d['free'] / d['total'],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          "${t('Còn trống', 'Free')} ${bytes(d['free'])} / ${bytes(d['total'])}",
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          if (!files) ...[
            section(t('Trên điện thoại', 'On this device')),
            ListenableBuilder(
              listenable: s.downloads,
              builder: (_, _) {
                final done = s.downloads.jobs.where(
                  (j) => j['state'] == 'done',
                );
                final speed = s.downloads.jobs
                    .where((j) => j['state'] == 'running')
                    .fold<int>(0, (v, j) => v + ((j['speed'] ?? 0) as int));
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: badge(Icons.offline_pin_outlined),
                    title: Text(t('Thư viện ngoại tuyến', 'Offline library')),
                    subtitle: Text(
                      s.downloads.busy
                          ? "${t('Đang tải', 'Active')} · ${s.downloads.running.length}   ${bytes(speed)}/s"
                          : "${done.length} ${t('tập tin', 'files')}   ·   ${bytes(done.fold<int>(0, (v, j) => v + (j['size'] as int)))}",
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => setState(() => tab = 2),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget settings(BuildContext ctx, Session s) {
    final t = s.tr;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: const Text('English'),
          value: s.english,
          onChanged: (v) {
            s.config['en'] = v;
            s.save();
          },
        ),
        ListTile(
          title: Text(t('Giao diện', 'Theme')),
          trailing: DropdownButton<int>(
            value: s.config['theme'] ?? 0,
            items: [
              for (final e in [
                t('Tối', 'Dark'),
                t('Sáng', 'Light'),
                t('Hệ thống', 'System'),
              ].indexed)
                DropdownMenuItem(value: e.$1, child: Text(e.$2)),
            ],
            onChanged: (i) {
              s.config['theme'] = i;
              s.save();
            },
          ),
        ),
        ListTile(
          title: Text(t('Địa chỉ dự phòng', 'Fallback address')),
          subtitle: const Text('IPv4:47431'),
          onTap: () async {
            String v = s.manual;
            final value = await showDialog<String>(
              context: ctx,
              builder: (c) => AlertDialog(
                title: const Text('IPv4:port'),
                content: TextFormField(
                  initialValue: v,
                  onChanged: (x) => v = x.trim(),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, v),
                    child: const Text('OK'),
                  ),
                ],
              ),
            );
            if (value != null) {
              s.manual = value;
              if (s.profile != null) {
                await s.connect();
              } else if (ctx.mounted) {
                await scan(ctx, s);
              }
            }
          },
        ),
        if (s.profile != null)
          ListTile(
            title: Text(t('Quên máy tính', 'Forget PC')),
            subtitle: Text(s.profile!['name']),
            onTap: s.connecting ? null : s.forget,
          ),
        const Divider(),
        const ListTile(
          title: Text('Aevor   0.4.3'),
          subtitle: Text('Seamless by nature.'),
        ),
      ],
    );
  }
}
