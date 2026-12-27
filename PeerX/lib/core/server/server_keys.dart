import 'dart:convert';
import '../settings/settings_service.dart';

/// Each server's long-term public key, remembered the first time this phone
/// connects to it (over TLS). Signed notices from a server, such as "I'm
/// moving", are only trusted if they verify against the key remembered here.
class ServerKeys {
  ServerKeys._();
  static final ServerKeys instance = ServerKeys._();

  static const _kKeys = 'server_keys_v1';
  static const _kVer  = 'server_notice_v1';

  Map<String, String>? _keys;
  Map<String, int>? _versions;

  Map<String, String> get _k => _keys ??= _read<String>(_kKeys, (v) => v is String ? v : null);
  Map<String, int> get _v => _versions ??= _read<int>(_kVer, (v) => v is num ? v.toInt() : null);

  static Map<String, T> _read<T>(String key, T? Function(Object?) conv) {
    final out = <String, T>{};
    try {
      final raw = SettingsService().rawString(key);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          final c = conv(v);
          if (k is String && c != null) out[k] = c;
        });
      }
    } catch (_) {}
    return out;
  }

  /// Drops what's in memory so the next read comes from storage (tests).
  void reset() {
    _keys = null;
    _versions = null;
  }

  String? pinned(String url) => _k[url];

  /// Called with the key a server announces when we connect. The first one is
  /// remembered. Returns false if it differs from the one remembered, in which
  /// case notices from this server are not trusted.
  Future<bool> observe(String url, String key) async {
    final have = _k[url];
    if (have == null) {
      await pin(url, key);
      return true;
    }
    return have == key;
  }

  Future<void> pin(String url, String key) async {
    _k[url] = key;
    await SettingsService().putString(_kKeys, jsonEncode(_k));
  }

  /// The newest notice from [url] that was applied.
  int lastVersion(String url) => _v[url] ?? 0;

  Future<void> setVersion(String url, int v) async {
    _v[url] = v;
    await SettingsService().putString(_kVer, jsonEncode(_v));
  }
}
