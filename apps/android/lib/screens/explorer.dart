import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:dio/dio.dart';
import '../providers/session.dart';
import '../services/link.dart';
import 'library.dart';
import 'preview.dart';
import 'send.dart';

class Explorer extends StatefulWidget {
  final Session s;
  final String id;
  final int revision;
  final VoidCallback back;
  final bool active;
  const Explorer({
    super.key,
    required this.s,
    required this.id,
    required this.revision,
    required this.back,
    required this.active,
  });
  @override
  State<Explorer> createState() => _ExplorerState();
}

class _ExplorerState extends State<Explorer> {
  String path = '', q = '', sort = 'name', filter = '*';
  bool loading = true, grid = false, error = false, adding = false;
  CancelToken? pending;
  String problem = "";
  int seq = 0, total = 0;
  Timer? timer;
  List<Json> items = [];
  final selected = <String>{};
  final input = TextEditingController();
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(Explorer old) {
    super.didUpdateWidget(old);
    if (widget.revision != old.revision) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    pending?.cancel();
    input.dispose();
    super.dispose();
  }

  Future<void> load([bool more = false]) async {
    final n = ++seq;
    pending?.cancel();
    pending = CancelToken();
    final t = widget.s.tr;
    setState(() {
      loading = true;
      error = false;
    });
    try {
      final page = await widget.s.link!.files(
        widget.id,
        path,
        offset: more ? items.length : 0,
        q: q,
        sort: sort,
        cancel: pending,
      );
      if (!mounted || seq != n) return;
      if (!more) items.clear();
      items.addAll(List<Json>.from(page['items']));
      total = page['total'];
      selected.removeWhere((p) => !items.any((e) => e['path'] == p));
    } catch (e) {
      if (mounted && seq == n) {
        final code = e is DioException ? e.response?.statusCode : null;
        problem = switch (code) {
          401 => t('Cần ghép nối lại', 'Pair again'),
          403 => t('Không có quyền đọc thư mục', 'Folder access denied'),
          404 => t(
            'Không tìm thấy thư mục hoặc USB',
            'Folder or USB unavailable',
          ),
          413 => t(
            'Quá nhiều mục, hãy tìm theo tên',
            'Too many items, search by name',
          ),
          503 => t('Máy tính đang bận', 'Computer busy'),
          _ => t('Không đọc được thư mục', 'Cannot read folder'),
        };
        debugPrint(
          'directory failure: ${code ?? (e is DioException ? e.type.name : e.runtimeType)}',
        );
        error = true;
        if (!more || code == 403 || code == 401 || code == 404) {
          items.clear();
          total = 0;
          selected.clear();
        }
        if (code == 403 || code == 404 || code == 401) {
          unawaited(widget.s.refresh());
        }
      }
    }
    if (mounted && n == seq) setState(() => loading = false);
  }

  void go(String p) {
    path = p;
    q = '';
    filter = '*';
    timer?.cancel();
    input.clear();
    items.clear();
    selected.clear();
    load();
  }

  void toggle(String p) => setState(() {
    if (!selected.remove(p)) selected.add(p);
  });
  Future<void> add(List<Json> rows) async {
    if (adding) return;
    setState(() => adding = true);
    final s = widget.s;
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final item in rows) {
        await s.downloads.add(item, widget.id);
      }
      selected.clear();
      messenger.showSnackBar(
        SnackBar(content: Text(s.tr('Đã thêm vào hàng đợi', 'Queued'))),
      );
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(s.tr('Không thể thêm hết tập tin', 'Queue incomplete')),
        ),
      );
    }
    if (mounted) setState(() => adding = false);
  }

  Widget tile(Json e) {
    final s = widget.s;
    final dir = e['dir'] as bool;
    final String name = e['name'], p = e['path'];
    final chosen = selected.contains(p);
    final ext = name.split('.').last.toLowerCase();
    void tap() {
      if (selected.isNotEmpty) {
        toggle(p);
      } else if (dir) {
        go(p);
      } else if (supports(ext)) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Preview(
              api: s.link!,
              drive: widget.id,
              item: e,
              download: () => add([e]),
              english: s.english,
            ),
          ),
        );
      } else {
        add([e]);
      }
    }

    Widget icon = Icon(
      dir ? Icons.folder_rounded : Icons.insert_drive_file_outlined,
      color: Theme.of(context).colorScheme.primary,
      size: grid ? 46 : 30,
    );
    if (!dir && images.contains(ext)) {
      icon = Thumb(
        key: ValueKey('$p${e['modified']}'),
        api: s.link!,
        params: {'drive': widget.id, 'path': p},
        size: grid ? 60 : 38,
      );
    }
    final title = Text(name, maxLines: 2, overflow: TextOverflow.ellipsis);
    final detail = Text(
      "${dir ? '' : bytes(e['size'])}  ${DateTime.fromMillisecondsSinceEpoch(e['modified']).toString().substring(0, 10)}",
      style: Theme.of(context).textTheme.bodySmall,
    );
    final button = IconButton(
      icon: Icon(chosen ? Icons.check_circle : Icons.download_outlined),
      onPressed: adding ? null : () => selected.isEmpty ? add([e]) : toggle(p),
    );
    if (grid) {
      return Card(
        child: InkWell(
          onLongPress: () => toggle(p),
          onTap: tap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [icon, title, detail, button],
          ),
        ),
      );
    }
    return ListTile(
      leading: icon,
      title: title,
      subtitle: detail,
      selected: chosen,
      trailing: button,
      onTap: tap,
      onLongPress: () => toggle(p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.s.tr;
    final parts = path.isEmpty ? <String>[] : path.split('/');
    final drive = widget.s.drives
        .where((d) => d['id'] == widget.id)
        .firstOrNull;
    final writable = drive?['writable'] == true;
    final name = drive?['name'] as String? ?? 'USB';
    void showAdd() {
      FocusScope.of(context).unfocus();
      addToDrive(context, widget.s, widget.id, path);
    }

    final rows = items
        .where(
          (e) =>
              filter == '*' ||
              e['dir'] ||
              e['name'].toString().toLowerCase().endsWith('.$filter'),
        )
        .toList();
    return PopScope(
      canPop: !widget.active,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !widget.active) return;
        if (parts.isEmpty) {
          widget.back();
        } else {
          go(parts.take(parts.length - 1).join('/'));
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: widget.back,
                              tooltip: t('Danh sách USB', 'USB drives'),
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                size: 20,
                              ),
                            ),
                            TextButton(
                              onPressed: () => go(''),
                              child: Text(name),
                            ),
                            for (final e in parts.indexed)
                              TextButton(
                                onPressed: () =>
                                    go(parts.take(e.$1 + 1).join('/')),
                                child: Text('›  ${e.$2}'),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (!writable)
                      TextButton.icon(
                        onPressed: showAdd,
                        icon: const Icon(Icons.lock_outline, size: 16),
                        label: Text(t('Chỉ đọc', 'Read only')),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        onChanged: (v) {
                          timer?.cancel();
                          timer = Timer(const Duration(milliseconds: 300), () {
                            q = v;
                            load();
                          });
                        },
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: t('Tìm kiếm', 'Search'),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.sort),
                      onSelected: (v) {
                        sort = v;
                        load();
                      },
                      itemBuilder: (_) => [
                        for (final e in {
                          'name': t('Tên', 'Name'),
                          'size': t('Kích thước', 'Size'),
                          'modified': t('Ngày', 'Date'),
                        }.entries)
                          PopupMenuItem(value: e.key, child: Text(e.value)),
                      ],
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.filter_alt_outlined),
                      onSelected: (v) => setState(() => filter = v),
                      itemBuilder: (_) => [
                        for (final ext in {
                          '*',
                          ...items
                              .where((e) => !e['dir'])
                              .map(
                                (e) => e['name']
                                    .toString()
                                    .split('.')
                                    .last
                                    .toLowerCase(),
                              ),
                        })
                          PopupMenuItem(value: ext, child: Text(ext)),
                      ],
                    ),
                    IconButton(
                      onPressed: () => setState(() => grid = !grid),
                      icon: Icon(grid ? Icons.list : Icons.grid_view),
                    ),
                  ],
                ),
              ),
              if (selected.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.download),
                  label: Text(
                    "${t('Tải xuống', 'Download')} (${selected.length})",
                  ),
                  onPressed: adding
                      ? null
                      : () => add(
                          items
                              .where((e) => selected.contains(e['path']))
                              .toList(),
                        ),
                ),
              if (loading || adding) const LinearProgressIndicator(),
              if (error)
                TextButton(
                  onPressed: () => load(items.isNotEmpty),
                  child: Text("$problem · ${t('Thử lại', 'Retry')}"),
                ),
              if (!error && !loading && rows.isEmpty)
                Text(t('Không có tập tin', 'No files')),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: load,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (grid)
                        SliverGrid.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 240,
                                mainAxisExtent: 206,
                              ),
                          itemCount: rows.length,
                          itemBuilder: (_, i) => tile(rows[i]),
                        )
                      else
                        SliverList.builder(
                          itemCount: rows.length,
                          itemBuilder: (_, i) => tile(rows[i]),
                        ),
                      if (!error && items.length < total)
                        SliverToBoxAdapter(
                          child: TextButton(
                            onPressed: loading ? null : () => load(true),
                            child: Text(t('Xem thêm', 'More')),
                          ),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 92)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            right: 20,
            bottom: 20,
            child: FloatingActionButton(
              heroTag: null,
              tooltip: t('Thêm vào USB', 'Add to USB'),
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              onPressed: showAdd,
              child: const Icon(Icons.add_rounded, size: 32),
            ),
          ),
        ],
      ),
    );
  }
}

class Thumb extends StatefulWidget {
  final Link api;
  final Json params;
  final double size;
  const Thumb({
    super.key,
    required this.api,
    required this.params,
    required this.size,
  });
  @override
  State<Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<Thumb> {
  late final future = widget.api.dio.get(
    'files/thumbnail',
    queryParameters: widget.params,
    options: Options(responseType: ResponseType.bytes),
  );
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: future,
    builder: (_, snap) => snap.hasData
        ? Image.memory(
            snap.data!.data,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
          )
        : const Icon(Icons.image_outlined),
  );
}
