import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:dio/dio.dart';
import 'package:video_player/video_player.dart';
import '../services/link.dart';
import '../services/queue.dart';

const images = {'jpg', 'jpeg', 'png', 'gif', 'webp'};
const media = {'mp3', 'wav', 'flac', 'mp4', 'mkv'};
bool supports(String ext) =>
    images.contains(ext) || media.contains(ext) || ext == 'txt' || ext == 'pdf';

class Preview extends StatefulWidget {
  final Link api;
  final String drive;
  final Json item;
  final VoidCallback download;
  final bool english;
  const Preview({
    super.key,
    required this.api,
    required this.drive,
    required this.item,
    required this.download,
    required this.english,
  });
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> {
  HttpServer? server;
  VideoPlayerController? player;
  final cancel = CancelToken();
  late final params = {'drive': widget.drive, 'path': widget.item['path']};
  late final ext = widget.item['name'].toString().split('.').last.toLowerCase();
  final secret = base64Url.encode(
    List.generate(32, (_) => Random.secure().nextInt(256)),
  );
  File? temp;
  int page = 0, count = 0;
  late Future<Widget> body = load();
  Future<void> proxy(HttpRequest r) async {
    final out = r.response;
    final token = CancelToken();
    try {
      if (r.uri.path != '/a/$secret.$ext' || r.method != 'GET') {
        out.statusCode = 403;
        return;
      }
      final range = r.headers.value('range');
      final remote = await widget.api.dio.get<ResponseBody>(
        'files/stream',
        queryParameters: params,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Range': ?range},
        ),
      );
      out.statusCode = remote.statusCode!;
      for (final key in [
        'content-type',
        'content-length',
        'accept-ranges',
        'content-range',
      ]) {
        final value = remote.headers.value(key);
        if (value != null) out.headers.set(key, value);
      }
      await out.addStream(remote.data!.stream);
    } catch (_) {
      token.cancel();
    } finally {
      await out.close().catchError((_) {});
    }
  }

  Future<Widget> load() async {
    final api = widget.api;
    if (media.contains(ext)) {
      final local = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (!mounted) {
        await local.close();
        return const SizedBox();
      }
      server = local;
      local.listen(proxy);
      final p = player = VideoPlayerController.networkUrl(
        Uri.parse('http://127.0.0.1:${local.port}/a/$secret.$ext'),
      );
      await p.initialize();
      await p.play();
      return ValueListenableBuilder(
        valueListenable: p,
        builder: (_, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value.hasError) const Icon(Icons.error_outline),
            if (['mp4', 'mkv'].contains(ext))
              Flexible(
                child: AspectRatio(
                  aspectRatio: value.aspectRatio,
                  child: VideoPlayer(p),
                ),
              )
            else
              const Icon(Icons.graphic_eq, size: 80),
            VideoProgressIndicator(
              p,
              allowScrubbing: true,
              padding: const EdgeInsets.all(20),
            ),
            IconButton.filled(
              onPressed: value.isPlaying ? p.pause : p.play,
              icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
            ),
          ],
        ),
      );
    }
    if (ext == 'pdf') {
      if (temp == null) {
        if (widget.item['size'] > 100 * 1024 * 1024) {
          throw const FormatException();
        }
        temp = File(
          "${await native.invokeMethod('cache')}/preview-$secret.pdf",
        );
        await api.dio.download(
          'files/stream',
          temp!.path,
          queryParameters: params,
          cancelToken: cancel,
        );
      }
      final pdf = await native.invokeMapMethod<String, dynamic>('pdf', {
        'path': temp!.path,
        'page': page,
      });
      count = pdf!['count'];
      return Column(
        children: [
          Expanded(child: InteractiveViewer(child: Image.memory(pdf['image']))),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: page == 0 ? null : () => turn(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${page + 1} / $count'),
              IconButton(
                onPressed: page + 1 >= count ? null : () => turn(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      );
    }
    final text = ext == 'txt';
    final full = widget.item['size'] <= 16 * 1024 * 1024;
    final result = await api.dio.get(
      !full && !text ? 'files/thumbnail' : 'files/stream',
      queryParameters: params,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          if (text && widget.item['size'] > 0) 'Range': 'bytes=0-262143',
        },
      ),
    );
    return text
        ? SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: SelectableText(
              utf8.decode(result.data, allowMalformed: true),
            ),
          )
        : InteractiveViewer(
            maxScale: 6,
            child: Image.memory(result.data, cacheWidth: 1800),
          );
  }

  void turn(int delta) => setState(() {
    page += delta;
    body = load();
  });
  @override
  void dispose() {
    cancel.cancel();
    player?.dispose();
    server?.close(force: true);
    if (temp?.existsSync() == true) temp!.delete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.item['name']),
      actions: [
        IconButton(
          onPressed: widget.download,
          icon: const Icon(Icons.download),
        ),
      ],
    ),
    body: Center(
      child: FutureBuilder(
        future: body,
        builder: (_, snap) => snap.hasError
            ? Text(
                widget.english
                    ? 'Preview unavailable · Download to open'
                    : 'Không thể xem trước · Tải về để mở',
              )
            : snap.data ?? const CircularProgressIndicator(),
      ),
    ),
  );
}
