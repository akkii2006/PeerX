import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import '../cloud/cloud_api.dart';
import '../cloud/cloud_store.dart';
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
  final String kind; // 'c' Cloud, 'm' Mail
  final String pid;
  final Uint8List pub;
  const WebLink(this.kind, this.pid, this.pub);

  bool get mail => kind == 'm';

  static WebLink? parse(String raw) {
    final p = raw.trim().split(':');
    if (p.length != 5 || p[0] != 'pxweb' || p[1] != '1' || (p[2] != 'c' && p[2] != 'm')) return null;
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

class WebSession {
  final String id, kind, label;
  final int until, at;
  const WebSession(this.id, this.kind, this.label, this.until, this.at);
}

class WebLogin {
  static CloudApi get _api => CloudStore.instance.api;

  /// Says yes to a computer. [keep] null: until signed out. Returns an error.
  static Future<String?> approve(WebLink l, Duration? keep) async {
    final store = CloudStore.instance;
    final keys = store.keys;
    if (!store.loggedIn || keys == null) return 'Log in to PeerX Cloud first';
    final r = Random.secure();
    final sk = Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
    final until = keep == null ? 0 : DateTime.now().add(keep).millisecondsSinceEpoch;
    final payload = <String, dynamic>{'sk': base64Encode(sk), 'fk': base64Encode(keys.files), 'id': keys.id, 'until': until};
    if (l.mail) {
      final m = MailService.instance.webPayload();
      if (m == null) return 'Set up PeerX Mail first';
      payload.addAll(m);
    }
    try {
      final box = await MailCrypto.seal(l.pub, utf8.encode(jsonEncode(payload)));
      await _api.mailJson('POST', '/web/approve', {'pid': l.pid, 'kind': l.kind, 'until': until, 'sk': base64Encode(sk), 'box': base64Encode(box)});
      return null;
    } on CloudError catch (e) {
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Cloud";
    }
  }

  static Future<List<WebSession>> sessions() async {
    final j = await _api.mailJson('GET', '/web/sessions');
    return [
      for (final x in (j['sessions'] as List? ?? const []).cast<Map>())
        WebSession(x['id'] as String, x['kind'] as String? ?? 'c', x['label'] as String? ?? '', (x['until'] as num?)?.toInt() ?? 0, (x['at'] as num?)?.toInt() ?? 0),
    ];
  }

  static Future<void> end(String id) => _api.mailJson('POST', '/web/end', {'id': id});
  static Future<void> endAll() => _api.mailJson('POST', '/web/end', {'all': true});
}
