import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// A PeerX Cloud account's key. It has nothing to do with PeerX: it is made
/// fresh on the phone and never leaves it.
///
/// From one 32-byte secret come two keys (HKDF-SHA256, salt "peerx-cloud"):
///   "sign"  an Ed25519 key that proves who you are to the server
///   "files" the AES-256 key every file's own key is locked with
/// The Cloud ID is "PeerX-" and the first 20 hex digits of SHA-256 of the
/// signing public key (must match idOf in the relay's cloud.ts). Before build
/// 82 it started "c-": [legacyId], still accepted everywhere.
///
/// Written down it looks like `pxk-7F3A-9E2C-…`: the secret plus a 2-byte
/// check, in Crockford base32, so a typo is caught instead of logging into
/// nothing.
class CloudKeys {
  CloudKeys._(this.seed, this.id, this.signPair, this.publicKey, this.files);

  final Uint8List seed;
  final String id;
  final SimpleKeyPair signPair;
  final String publicKey; // base64
  final Uint8List files;

  /// The same ID as it was written before build 82.
  String get legacyId => 'c-${id.substring(id.indexOf('-') + 1)}';

  /// Whether [text] (either form, any case) names this account.
  bool isId(String text) {
    final t = text.trim().toLowerCase();
    final hex = id.substring(id.indexOf('-') + 1);
    return t == 'peerx-$hex' || t == 'c-$hex';
  }

  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static Future<CloudKeys> create() {
    final r = Random.secure();
    return fromSeed(Uint8List.fromList(List.generate(32, (_) => r.nextInt(256))));
  }

  static Future<CloudKeys> fromSeed(Uint8List seed) async {
    if (seed.length != 32) throw ArgumentError('seed');
    final salt = utf8.encode('peerx-cloud');
    Future<Uint8List> derive(String info) async {
      final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
          .deriveKey(secretKey: SecretKey(seed), nonce: salt, info: utf8.encode(info));
      return Uint8List.fromList(await k.extractBytes());
    }

    final signSeed = await derive('sign');
    final files = await derive('files');
    final pair = await Ed25519().newKeyPairFromSeed(signSeed);
    final pub = Uint8List.fromList((await pair.extractPublicKey()).bytes);
    final digest = await Sha256().hash(pub);
    final id = 'PeerX-${digest.bytes.take(10).map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
    return CloudKeys._(seed, id, pair, base64Encode(pub), files);
  }

  /// Reads a written-down key. Null if it isn't one (or has a typo).
  static Future<CloudKeys?> fromText(String text) async {
    final bytes = await decodeText(text);
    return bytes == null ? null : fromSeed(bytes);
  }

  /// The 32-byte secret from its written form, or null.
  static Future<Uint8List?> decodeText(String text) async {
    var t = text.toUpperCase().replaceAll(RegExp(r'\s|-'), '');
    if (t.startsWith('PXK')) t = t.substring(3);
    t = t.replaceAll('O', '0').replaceAll('I', '1').replaceAll('L', '1');
    if (t.length != 55) return null;
    var acc = 0, bits = 0;
    final out = <int>[];
    for (final ch in t.split('')) {
      final v = _alphabet.indexOf(ch);
      if (v < 0) return null;
      acc = (acc << 5) | v;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.add((acc >> bits) & 0xff);
      }
      acc &= (1 << bits) - 1;
    }
    // Leftover bits must be zero: a typo in the last character is caught too.
    if (out.length != 34 || acc != 0) return null;
    final seed = Uint8List.fromList(out.sublist(0, 32));
    final check = (await Sha256().hash(seed)).bytes;
    if (out[32] != check[0] || out[33] != check[1]) return null;
    return seed;
  }

  /// The key written down: `pxk-XXXX-XXXX-…`.
  Future<String> toText() async {
    final check = (await Sha256().hash(seed)).bytes;
    final data = [...seed, check[0], check[1]];
    final sb = StringBuffer();
    var acc = 0, bits = 0;
    for (final b in data) {
      acc = (acc << 8) | b;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        sb.write(_alphabet[(acc >> bits) & 31]);
      }
      acc &= (1 << bits) - 1;
    }
    if (bits > 0) sb.write(_alphabet[(acc << (5 - bits)) & 31]);
    final s = sb.toString();
    final groups = <String>[for (var i = 0; i < s.length; i += 4) s.substring(i, min(i + 4, s.length))];
    return 'pxk-${groups.join('-')}';
  }

  /// Signs [text] with this account's key (base64).
  Future<String> sign(String text) async {
    final sig = await Ed25519().sign(utf8.encode(text), keyPair: signPair);
    return base64Encode(sig.bytes);
  }
}
