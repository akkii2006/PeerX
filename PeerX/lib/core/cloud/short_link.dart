import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../settings/settings_service.dart';
import '../worker/bg.dart';
import 'cloud_crypto.dart';
import 'cloud_store.dart';

/// Short links: `abcde.peerx.win` opens any address. Only PeerX Cloud account
/// holders can make them.
///
/// The 5-letter code never leaves the phone or the link. From it come a
/// lookup tag and a key (PBKDF2-SHA256, 100000 rounds, salt "peerx-short-v1",
/// 64 bytes: tag = bytes 0-15, key = bytes 32-63). With a password, the key is
/// PBKDF2(code|password, bytes 16-31, 100000, 32 bytes). The server keeps only
/// the tag and the sealed address. Must match shortCore in
/// PeerX-relay/src/cloudWeb.ts.
const shortDomain = 'peerx.win';
const _rounds = 100000;
const _alphabet = 'abcdefghijkmnpqrstuvwxyz23456789';
/// Names that are something else on the domain.
const _reserved = {'relay', 'cloud', 'admin', 'login', 'proxy', 'media', 'files', 'share', 'stats', 'store', 'staff', 'pzapp', 'peerx', 'peerz'};

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');

/// A new random code (5 lowercase letters and digits, nothing confusable).
String newShortCode([Random? r]) {
  final rnd = r ?? Random.secure();
  for (;;) {
    final c = String.fromCharCodes(List.generate(5, (_) => _alphabet.codeUnitAt(rnd.nextInt(_alphabet.length))));
    if (!_reserved.contains(c)) return c;
  }
}

Future<List<int>> _pbkdf(String pass, List<int> salt, int bits) async {
  final k = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _rounds, bits: bits).deriveKey(secretKey: SecretKey(utf8.encode(pass)), nonce: salt);
  return k.extractBytes();
}

Future<({String tag, String ct})> _sealShort(String code, String url, String password) async {
  final d = await _pbkdf(code, utf8.encode('peerx-short-v1'), 512);
  final tag = _b64u(d.sublist(0, 16));
  final key = password.isEmpty ? d.sublist(32, 64) : await _pbkdf('$code|$password', d.sublist(16, 32), 256);
  final ct = base64Encode(await cloudSeal(Uint8List.fromList(key), Uint8List.fromList(utf8.encode(url))));
  return (tag: tag, ct: ct);
}

/// The tag and sealed address for [code] (slow on purpose: a background worker).
Future<({String tag, String ct})> sealShort(String code, String url, String password) => bg(() => _sealShort(code, url, password));

/// Reads a sealed address back (for tests and checks).
Future<String> openShort(String code, String ct, String password) => bg(() async {
      final d = await _pbkdf(code, utf8.encode('peerx-short-v1'), 512);
      final key = password.isEmpty ? d.sublist(32, 64) : await _pbkdf('$code|$password', d.sublist(16, 32), 256);
      return utf8.decode(await cloudOpen(Uint8List.fromList(key), base64Decode(ct)));
    });

/// Whether [text] is an address that can be shortened.
String? cleanUrl(String text) {
  var t = text.trim();
  if (t.isEmpty) return null;
  if (!RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false).hasMatch(t)) t = 'https://$t';
  final u = Uri.tryParse(t);
  if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty || !u.host.contains('.')) return null;
  if (t.length > 3000) return null;
  return t;
}

/// Whether [url] carries its own secret after "#" (a PeerX link, say), so
/// anyone with the short link could open it.
bool carriesSecret(String url) {
  final u = Uri.tryParse(url);
  return u != null && u.host.endsWith(shortDomain) && u.fragment.isNotEmpty;
}

class ShortLink {
  final String code, url, tag;
  final int at, expires;
  final bool pw;
  const ShortLink({required this.code, required this.url, required this.tag, required this.at, required this.expires, required this.pw});
  String get link => 'https://$code.$shortDomain';
  Map<String, dynamic> toJson() => {'c': code, 'u': url, 'g': tag, 't': at, 'e': expires, 'p': pw};
  static ShortLink? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return ShortLink(code: j['c'] as String, url: j['u'] as String, tag: j['g'] as String, at: (j['t'] as num).toInt(), expires: (j['e'] as num).toInt(), pw: j['p'] == true);
    } catch (_) {
      return null;
    }
  }
}

/// The short links I made, kept on this phone (the server can't read them).
class ShortLinks {
  ShortLinks._();
  static final instance = ShortLinks._();

  String get _key => 'cloud_shorts_${CloudStore.instance.id}';

  List<ShortLink> all() {
    try {
      final l = jsonDecode(SettingsService().rawString(_key) ?? '[]') as List;
      final now = DateTime.now().millisecondsSinceEpoch;
      return [for (final j in l) ShortLink.fromJson(j)].whereType<ShortLink>().where((s) => s.expires == 0 || s.expires > now).toList()
        ..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<ShortLink> l) => SettingsService().putString(_key, jsonEncode([for (final s in l) s.toJson()]));

  /// Makes a short link for [url]. Returns it, or throws a CloudError.
  Future<ShortLink> make(String url, {String password = '', Duration? expiresIn}) async {
    final api = CloudStore.instance.api;
    final expires = expiresIn == null ? 0 : DateTime.now().add(expiresIn).millisecondsSinceEpoch;
    for (var tries = 0;; tries++) {
      final code = newShortCode();
      final s = await sealShort(code, url, password);
      try {
        await api.newShort(s.tag, s.ct, expires, password.isNotEmpty);
      } catch (e) {
        // Taken already (very rare): another code.
        if (tries < 3 && e.toString() == 'Taken') continue;
        rethrow;
      }
      final link = ShortLink(code: code, url: url, tag: s.tag, at: DateTime.now().millisecondsSinceEpoch, expires: expires, pw: password.isNotEmpty);
      await _save([link, ...all()]);
      return link;
    }
  }

  Future<void> remove(ShortLink s) async {
    await CloudStore.instance.api.deleteShort(s.tag);
    await _save(all().where((x) => x.tag != s.tag).toList());
  }
}
