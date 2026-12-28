import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../cloud/cloud_api.dart';
import '../cloud/cloud_records.dart';
import '../cloud/cloud_store.dart';
import '../settings/settings_service.dart';
import '../mail/mail_crypto.dart';
import '../mail/mail_service.dart';

/// PeerX Cloud and PeerX Mail on a computer (cloud.peerx.win, mail.peerx.win).
///
/// The computer shows `pxweb:1:<c|m>:<pairing id>:<its one-time key>` as a QR
/// code. This phone makes a session key and seals it, with the keys the
/// computer needs, to the key in the code itself (so nobody on the way can
/// swap it). The server gets the session key and the end time, never the
/// files or mail keys. See PeerX-relay/src/web.ts.
class WebLink {
  final String kind; // 'c' Cloud, 'm' Mail, 'a' every PeerX site
  final String pid;
  final Uint8List pub;
  const WebLink(this.kind, this.pid, this.pub);

  bool get mail => kind == 'm';
  bool get all => kind == 'a';
  bool get cloud => kind != 'm';

  static WebLink? parse(String raw) {
    final p = raw.trim().split(':');
    if (p.length != 5 || p[0] != 'pxweb' || p[1] != '1' || !const {'c', 'm', 'a'}.contains(p[2])) return null;
    if (!RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(p[3])) return null;
    try {
      final pub = base64Url.decode(base64Url.normalize(p[4]));
      if (pub.length != 32) return null;
      return WebLink(p[2], p[3], Uint8List.fromList(pub));
    } catch (_) {
      return null;
    }
  }
}

/// The code shown beside the QR, to paste instead of scanning:
/// `PX-<C|M><base32 of the pairing id (16 bytes) + 10 bytes of SHA-256(key)>`.
/// The browser's key comes from the server, and must match the fingerprint.
Future<WebLink?> webLinkFromCode(String raw, Future<Map<String, dynamic>> Function(String pid) fetch) async {
  final t = raw.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (!t.startsWith('PX') || t.length < 10) return null;
  final kind = const {'M': 'm', 'C': 'c', 'A': 'a'}[t[2]];
  if (kind == null) return null;
  const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  var buf = 0, bits = 0;
  final out = <int>[];
  for (final ch in t.substring(3).split('')) {
    final v = a.indexOf(ch);
    if (v < 0) return null;
    buf = (buf << 5) | v;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.add((buf >> bits) & 0xff);
    }
    buf &= (1 << bits) - 1;
  }
  if (out.length != 26) return null;
  final pid = base64Url.encode(out.sublist(0, 16)).replaceAll('=', '');
  final j = await fetch(pid);
  final pub = base64Url.decode(base64Url.normalize(j['pub'] as String));
  final fp = (await Sha256().hash(pub)).bytes.sublist(0, 10);
  for (var i = 0; i < 10; i++) {
    if (fp[i] != out[16 + i]) throw const FormatException("That code doesn't match this computer");
  }
  return WebLink(kind, pid, Uint8List.fromList(pub));
}

class WebSession {
  final String id, kind, label;
  final int until, at;
  const WebSession(this.id, this.kind, this.label, this.until, this.at);
}

class WebLogin {
  static CloudApi get _api => CloudStore.instance.api;

  /// Says yes to a computer. [keep] null: until signed out. Returns an error.
  static Future<String?> approve(WebLink l, Duration? keep, {bool passwords = false}) async {
    final store = CloudStore.instance;
    final keys = store.keys;
    if (!store.loggedIn || keys == null) return 'Log in to PeerX Cloud first';
    final r = Random.secure();
    final sk = Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
    final until = keep == null ? 0 : DateTime.now().add(keep).millisecondsSinceEpoch;
    final payload = <String, dynamic>{'sk': base64Encode(sk), 'fk': base64Encode(keys.files), 'id': keys.id, 'until': until, 'dn': SettingsService().displayName.trim()};
    // Cloud on a computer: notes and calendar always; passwords only if
    // ticked; authenticator codes only with "Show on computer" on.
    final auth = SettingsService().rawString('auth_web') == '1' && SettingsService().rawString('auth_cloud') != '0';
    if (l.cloud) {
      payload['rk'] = {
        'notes': base64Encode(await CloudRecords.keyFor(keys.seed, 'notes')),
        'cal': base64Encode(await CloudRecords.keyFor(keys.seed, 'cal')),
        if (passwords) 'pw': base64Encode(await CloudRecords.keyFor(keys.seed, 'pw')),
        if (auth) 'auth': base64Encode(await CloudRecords.keyFor(keys.seed, 'auth')),
      };
    }
    if (l.mail || l.all) {
      // Every site: Mail comes along if it's set up on this phone.
      final m = MailService.instance.webPayload();
      if (m == null && l.mail) return 'Set up PeerX Mail first';
      if (m != null) payload.addAll(m);
    }
    try {
      final box = await MailCrypto.seal(l.pub, utf8.encode(jsonEncode(payload)));
      final done = await _api.mailJson('POST', '/web/approve', {'pid': l.pid, 'kind': l.kind, 'until': until, 'sk': base64Encode(sk), 'box': base64Encode(box), if (l.cloud && passwords) 'pw': true, if (l.cloud && auth) 'auth': true});
      // The browser's name is kept here, on this phone (not on the server).
      if (done['id'] is String && done['label'] is String) await _rememberLabel(done['id'] as String, done['label'] as String);
      return null;
    } on CloudError catch (e) {
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Cloud";
    }
  }

  static Map<String, String> _labels() {
    try {
      return {for (final e in (jsonDecode(SettingsService().rawString('web_labels') ?? '{}') as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  static Future<void> _rememberLabel(String id, String label) async {
    final m = _labels()..[id] = label;
    await SettingsService().putString('web_labels', jsonEncode(m));
  }

  static Future<List<WebSession>> sessions() async {
    final j = await _api.mailJson('GET', '/web/sessions');
    final labels = _labels();
    final list = [
      for (final x in (j['sessions'] as List? ?? const []).cast<Map>())
        WebSession(x['id'] as String, x['kind'] as String? ?? 'c', labels[x['id']] ?? (x['label'] as String? ?? ''), (x['until'] as num?)?.toInt() ?? 0, (x['at'] as num?)?.toInt() ?? 0),
    ];
    // Names of sessions that are gone: forgotten.
    if (labels.keys.any((k) => !list.any((s) => s.id == k))) {
      await SettingsService().putString('web_labels', jsonEncode({for (final s in list) if (labels[s.id] != null) s.id: labels[s.id]}));
    }
    return list;
  }

  static Future<void> end(String id) => _api.mailJson('POST', '/web/end', {'id': id});
  static Future<void> endAll() => _api.mailJson('POST', '/web/end', {'all': true});
}
