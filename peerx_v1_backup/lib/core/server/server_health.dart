import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../relay/relay_service.dart';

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

class ServerHealthService {
  /// Calls the relay's public /health endpoint and times the round trip.
  static Future<ServerHealth> check() async {
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(Uri.parse('${RelayService.httpUrl}/health'))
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
/// notice on Chats, the description and health in Settings).
class ServerInfo {
  ServerInfo._();
  static final ServerInfo _instance = ServerInfo._();
  factory ServerInfo() => _instance;

  final latest = ValueNotifier<ServerHealth?>(null);
  Timer? _timer;

  void start() {
    refresh();
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  Future<ServerHealth> refresh() async {
    final fresh = await ServerHealthService.check();
    final prev  = latest.value;

    // If the server can't be reached, keep showing the last message we saw
    // rather than making it vanish exactly when it's most useful.
    latest.value = (!fresh.reachable && prev != null)
        ? ServerHealth(
            reachable: false,
            error:     fresh.error,
            notice:    prev.notice,
            desc:      prev.desc,
            location:  prev.location,
          )
        : fresh;
    return latest.value!;
  }
}
