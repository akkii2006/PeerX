import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'server_keys.dart';
import 'server_registry.dart';

/// What a server tells phones when it is moving: use this address as the
/// default ("replace"), or also use it ("backup").
class MoveNotice {
  final int version;     // goes up with every notice
  final String mode;     // 'replace' or 'backup'
  final String url;      // the address
  final String newKey;   // the new server's long-term key (base64)
  final String signer;   // the key that signed it (base64)
  const MoveNotice(this.version, this.mode, this.url, this.newKey, this.signer);
}

/// Receiving and applying "this server is moving" notices. A notice is only
/// believed if it was signed by the key this phone remembered for the server
/// it arrived from, and the new address is only switched to after it has been
/// reached and has shown the key the notice names.
class ServerMigration {
  ServerMigration._();

  static MoveNotice? parse(String payload) {
    try {
      final j = jsonDecode(payload);
      if (j is! Map) return null;
      final v = j['v'], m = j['m'], u = j['u'], k = j['k'], s = j['s'];
      if (v is! num || m is! String || u is! String || k is! String || s is! String) return null;
      if (m != 'replace' && m != 'backup' && m != 'alias') return null;
      final url = ServerRegistry.normalize(u);
      if (url == null) return null;
      return MoveNotice(v.toInt(), m, url, k, s);
    } catch (_) {
      return null;
    }
  }

  /// Whether [sigB64] is a valid Ed25519 signature of [payload] by [keyB64].
  static Future<bool> verify(String payload, String sigB64, String keyB64) async {
    try {
      final key = base64Decode(keyB64);
      final sig = base64Decode(sigB64);
      if (key.length != 32 || sig.length != 64) return false;
      return await Ed25519().verify(
        utf8.encode(payload),
        signature: Signature(sig, publicKey: SimplePublicKey(key, type: KeyPairType.ed25519)),
      );
    } catch (_) {
      return false;
    }
  }

  /// Checks a notice that arrived on the link to [linkUrl]. Returns the notice
  /// if it is genuine and new, otherwise null. Nothing is changed.
  static Future<MoveNotice?> check(String linkUrl, String payload, String sig, {int? nowSeconds}) async {
    final pinned = ServerKeys.instance.pinned(linkUrl);
    if (pinned == null) return null;
    final n = parse(payload);
    if (n == null || n.signer != pinned) return null;
    if (!await verify(payload, sig, pinned)) return null;
    final now = nowSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    // "Also lives at" notices count on their own, beside move notices.
    final vKey = n.mode == 'alias' ? 'alias|$linkUrl' : linkUrl;
    if (n.version <= ServerKeys.instance.lastVersion(vKey)) return null; // old or repeated
    if (n.version > now + 86400) return null; // from the future: would block real notices
    return n;
  }

  static bool _busy = false;

  /// Called for every notice a server sends. Safe to call again and again: the
  /// server repeats it on each connection until it is applied.
  static Future<void> handle(String linkUrl, Map<String, dynamic> data) async {
    final payload = data['payload'], sig = data['sig'];
    if (payload is! String || sig is! String || payload.length > 1000 || sig.length > 200) return;
    if (_busy) return;
    _busy = true;
    try {
      final n = await check(linkUrl, payload, sig);
      if (n == null) return;
      final reg = ServerRegistry.instance;
      if (n.mode == 'alias') {
        // Another way in to this same server: only if it shows this server's key.
        if (n.newKey != n.signer) return;
        if (!reg.aliasesOf(linkUrl).contains(n.url)) {
          final shown = await probeKey(n.url);
          if (shown == null || shown != n.newKey) return; // tried again next time
          await ServerKeys.instance.pin(n.url, shown);
          await reg.addAlias(linkUrl, n.url);
        }
        await ServerKeys.instance.setVersion('alias|$linkUrl', n.version);
        return;
      }

      // Nothing to do if it is already the case.
      final already = n.mode == 'replace' ? n.url == reg.defaultUrl : reg.byUrl(n.url) != null;
      if (!already) {
        // The new address has to answer, and show the key the notice names.
        final shown = await probeKey(n.url);
        if (shown == null || shown != n.newKey) {
          return; // tried again next time the notice arrives
        }
        await ServerKeys.instance.pin(n.url, shown);
        if (n.mode == 'replace') {
          await reg.replaceDefault(n.url);
        } else {
          await reg.addBackup(n.url);
        }
      }
      await ServerKeys.instance.setVersion(linkUrl, n.version);
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  /// Opens [url], reads the key the server announces, and closes again.
  static Future<String?> probeKey(String url) async {
    WebSocket? ws;
    try {
      ws = await WebSocket.connect(url).timeout(const Duration(seconds: 10));
      final first = await ws.first.timeout(const Duration(seconds: 10));
      final j = jsonDecode(first as String);
      if (j is Map && j['type'] == 'challenge' && j['serverId'] is String) return j['serverId'] as String;
    } catch (_) {
    } finally {
      try {
        await ws?.close();
      } catch (_) {}
    }
    return null;
  }
}
