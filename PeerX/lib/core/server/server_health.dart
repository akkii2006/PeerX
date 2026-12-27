import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../settings/settings_service.dart';
import 'server_registry.dart';

class ServerHealth {
  final bool    reachable;
  final int?    latencyMs;
  final String? location;
  final int?    uptimeSec;
  final String? notice; // short banner for the Chats page
  final String? desc;   // longer text for Settings
  final String? error;

  const ServerHealth({
    required this.reachable,
    this.latencyMs,
    this.location,
    this.uptimeSec,
    this.notice,
    this.desc,
    this.error,
  });
}

String _primary() {
  final on = ServerRegistry.instance.enabledUrls;
  return on.isEmpty ? ServerRegistry.instance.defaultUrl : on.first;
}

class ServerHealthService {
  /// Calls the relay's public /health endpoint and times the round trip.
  static Future<ServerHealth> check([String? wssUrl]) async {
    final sw = Stopwatch()..start();
    final base = (wssUrl ?? _primary()).replaceFirst('wss://', 'https://');
    try {
      final res = await http
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 8));
      sw.stop();
      if (res.statusCode != 200) {
        return ServerHealth(reachable: false, error: 'HTTP ${res.statusCode}');
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return ServerHealth(
        reachable: json['ok'] == true,
        latencyMs: sw.elapsedMilliseconds,
        location:  json['location'] as String?,
        uptimeSec: (json['uptime'] as num?)?.toInt(),
        notice:    json['notice'] as String?,
        desc:      json['desc']   as String?,
      );
    } catch (e) {
      return const ServerHealth(reachable: false, error: 'Unreachable');
    }
  }
}

/// Keeps the latest server info fresh for every screen that shows it (the
/// notice on Chats, the description on the Servers page). The notice and the
/// description are saved on the phone, so they stay visible even when the
/// server can't be reached. They go away when the server stops sending them.
class ServerInfo {
  ServerInfo._();
  static final ServerInfo _instance = ServerInfo._();
  factory ServerInfo() => _instance;

  static const _cacheKey = 'server_info_cache';

  final latest = ValueNotifier<ServerHealth?>(null);
  Timer? _timer;

  void _loadCache() {
    if (latest.value != null) return;
    try {
      final raw = SettingsService().rawString(_cacheKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      latest.value = ServerHealth(
        reachable: false,
        error: 'Checking...',
        notice: j['n'] as String?,
        desc: j['d'] as String?,
        location: j['l'] as String?,
      );
    } catch (_) {}
  }

  Future<void> _saveCache(ServerHealth h) async {
    // Nothing to show means nothing to keep: a removed notice is removed here too.
    if (h.notice == null && h.desc == null) {
      await SettingsService().putString(_cacheKey, '{}');
      return;
    }
    await SettingsService().putString(_cacheKey, jsonEncode({'n': h.notice, 'd': h.desc, 'l': h.location}));
  }

  void start() {
    _loadCache();
    refresh();
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  Future<ServerHealth> refresh() async {
    final fresh = await ServerHealthService.check();
    final prev  = latest.value;

    if (fresh.reachable) {
      latest.value = fresh;
      await _saveCache(fresh);
    } else {
      // Can't reach it: keep showing what we last heard.
      latest.value = ServerHealth(
        reachable: false,
        error:     fresh.error,
        notice:    prev?.notice,
        desc:      prev?.desc,
        location:  prev?.location,
      );
    }
    return latest.value!;
  }
}
