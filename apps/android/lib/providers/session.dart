import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../services/link.dart';
import '../services/upload.dart';
import '../services/queue.dart';

final sessionProvider = ChangeNotifierProvider((ref) => Session());

class Session extends ChangeNotifier with WidgetsBindingObserver {
  final downloads = Queue();
  Upload? upload;
  Json config = {}, peers = {};
  Link? link;
  List<Json> drives = [];
  String state = 'search', manual = '';
  bool initialized = false, connecting = false, foreground = true;
  int revision = 0, attempt = 0;
  Timer? retry, health, eventsRetry;
  int statusFailures = 0;
  Json? get profile => config['pc'];
  bool get english => config['en'] == true;
  String tr(String vi, String en) => english ? en : vi;
  Future<void> save() async {
    await native.invokeMethod('write', jsonEncode(config));
    notifyListeners();
  }

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    foreground =
        lifecycle == null ||
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    try {
      config = jsonDecode(await native.invokeMethod('read'));
      await downloads.init();
      initialized = true;
      native.setMethodCallHandler((call) async {
        if (call.method == 'timeout') {
          upload?.cancel.cancel();
          downloads.timeout();
          return;
        }
        if (call.method == 'found') {
          final peer = Map<String, dynamic>.from(call.arguments);
          if (!lan(peer['ip'])) return;
          peers["${peer['id']}@${peer['ip']}"] = peer;
          if (profile == null) state = 'unpaired';
          if (foreground &&
              peer['id'] == profile?['id'] &&
              link == null &&
              !connecting) {
            unawaited(connect());
          }
          notifyListeners();
        }
      });
      health = Timer.periodic(const Duration(seconds: 24), (_) {
        if (foreground && link != null) refresh();
      });
      if (foreground) await search();
    } catch (_) {
      state = 'error';
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!initialized) return;
    if (state == AppLifecycleState.resumed) {
      if (foreground) return;
      foreground = true;
      if (link != null) {
        unawaited(refresh());
        unawaited(listenForEvents(link!));
      } else if (!connecting) {
        unawaited(search());
      }
      return;
    }
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (!foreground) return;
      foreground = false;
      retry?.cancel();
      eventsRetry?.cancel();
      statusRetry?.cancel();
      link?.disconnectEvents();
    }
  }

  Future<void> search() async {
    if (link == null) state = 'search';
    notifyListeners();
    try {
      await native.invokeMethod('scan');
    } catch (_) {
      state = 'discovery';
    }
    if (profile != null && link == null) {
      await connect();
    } else if (profile == null) {
      state = 'unpaired';
      notifyListeners();
    }
  }

  Json? queuedQr;
  Link? connectingApi;
  Future<void> connect([Json? qr]) async {
    if (connecting && qr != null) {
      queuedQr = qr;
      connectingApi?.close();
      return;
    }
    if (connecting) return;
    final pc = qr ?? profile;
    if (pc == null) return;
    connecting = true;
    retry?.cancel();
    clear();
    state = 'search';
    notifyListeners();
    final candidates = peers.values.where((e) => e['id'] == pc['id']);
    final options = <String>{
      if (manual.isNotEmpty) manual,
      for (final peer in candidates) "${peer['ip']}:${peer['port']}",
      if (pc['last'] != null) pc['last'],
      for (final ip in pc['ips']) "$ip:${pc['port']}",
    };
    String reason = 'offline';
    try {
      for (final address in options) {
        if (queuedQr != null) break;
        Link? api;
        try {
          final parts = address.split(':');
          api = Link(parts.first, int.parse(parts.last), pc['fp']);
          connectingApi = api;
          await api.verify(pc);
          pc['last'] = address;
          config['pc'] = pc;
          await save();
          link = api;
          await refresh();
          if (link == api) {
            if (statusFailures == 0) attempt = 0;
            if (foreground) unawaited(listenForEvents(api));
          }
          return;
        } on DioException catch (e) {
          if (e.response?.statusCode == 401 || e.response?.statusCode == 429) {
            reason = 'denied';
            api?.close();
            break;
          }
          if (e.type == DioExceptionType.badCertificate) reason = 'pin';
        } on FormatException {
          reason = 'protocol';
        } on Exception {
          reason = 'offline';
        }
        api?.close();
        link = null;
      }
      if (await native.invokeMethod<bool>('network') == false &&
          reason == 'offline') {
        reason = 'network';
      }
      state = reason;
      if (foreground && profile != null && reason != 'denied') schedule();
    } finally {
      connectingApi = null;
      connecting = false;
      final pending = queuedQr;
      queuedQr = null;
      if (pending != null) unawaited(connect(pending));
      notifyListeners();
    }
  }

  Future<void> listenForEvents(Link api) async {
    if (!foreground || link != api) return;
    try {
      await api.listen((event) {
        if (foreground &&
            link == api &&
            (event.startsWith('usb.') ||
                event == 'files.changed' ||
                event == 'server.connected')) {
          unawaited(refresh());
        }
      }, () => retryEvents(api));
    } on Exception {
      retryEvents(api);
    }
  }

  void retryEvents(Link api) {
    if (!foreground || link != api) return;
    eventsRetry?.cancel();
    eventsRetry = Timer(const Duration(seconds: 5), () {
      if (!foreground || link != api) return;
      unawaited(refresh());
      unawaited(listenForEvents(api));
    });
  }

  int request = 0;
  Timer? statusRetry;
  Future<void> refresh() async {
    final api = link;
    if (api == null) return;
    final index = ++request;
    try {
      final data = (await api.dio.get('status')).data;
      if (index != request || link != api) return;
      statusFailures = 0;
      statusRetry?.cancel();
      final previous = drives;
      drives = List<Json>.from(data['drives']);
      final ids = drives
          .where((d) => d['shared'])
          .map((d) => d['id'] as String)
          .toSet();
      state = data['paused']
          ? 'paused'
          : drives.isEmpty
          ? (previous.isEmpty ? 'waiting' : 'removed')
          : ids.isEmpty
          ? 'private'
          : 'ready';
      downloads.connect(api, profile!['id'], ids);
      revision++;
      notifyListeners();
    } on DioException catch (error) {
      if (api != link || index != request) return;
      final code = error.response?.statusCode;
      if (code == 401 || code == 403) {
        clear();
        state = 'denied';
        notifyListeners();
      } else if (!foreground) {
        return;
      } else if (++statusFailures >= 2) {
        lost();
      } else {
        statusRetry?.cancel();
        statusRetry = Timer(const Duration(seconds: 2), refresh);
      }
    }
  }

  void clear() {
    eventsRetry?.cancel();
    statusRetry?.cancel();
    statusFailures = 0;
    final old = link;
    link = null;
    drives = [];
    downloads.connect(null, null, {});
    old?.close();
    revision++;
  }

  void schedule() {
    retry?.cancel();
    if (!foreground) return;
    retry = Timer(Duration(seconds: min(30, 1 << min(5, attempt++))), search);
  }

  void lost() {
    clear();
    state = 'offline';
    notifyListeners();
    schedule();
  }

  Future<void> forget() async {
    retry?.cancel();
    clear();
    config.remove('pc');
    manual = '';
    state = 'unpaired';
    await save();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    retry?.cancel();
    health?.cancel();
    clear();
    super.dispose();
  }
}
