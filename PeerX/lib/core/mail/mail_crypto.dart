import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// PeerX Mail's keys and sealing. Matches the server (PeerX-relay/src/mail.ts)
/// and the iPhone notification extension byte for byte.
///
/// The mail key comes from the Cloud account's secret (HKDF-SHA256, salt
/// "peerx-cloud", info "mail"): the Cloud key is the only password, and
/// nothing about it involves PeerX.
///
///   sealed = ephemeral X25519 public (32) | nonce (12) | ciphertext | tag (16)
///   key    = HKDF-SHA256(X25519(eph, recipient), salt = eph | recipient,
///            info "peerx-mail", 32); AES-256-GCM
class MailKeys {
  MailKeys._(this.seed, this.pair, this.publicKey);
  final Uint8List seed; // the X25519 private key
  final SimpleKeyPair pair;
  final Uint8List publicKey;

  String get publicB64 => base64Encode(publicKey);

  /// From keys already made (the notification side).
  factory MailKeys.forNotify(List<int> seed, SimpleKeyPair pair, List<int> pub) => MailKeys._(Uint8List.fromList(seed), pair, Uint8List.fromList(pub));

  static Future<MailKeys> fromCloudSeed(List<int> cloudSeed) async {
    final k = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
        .deriveKey(secretKey: SecretKey(cloudSeed), nonce: utf8.encode('peerx-cloud'), info: utf8.encode('mail'));
    final seed = Uint8List.fromList(await k.extractBytes());
    final pair = await X25519().newKeyPairFromSeed(seed);
    final pub = Uint8List.fromList((await pair.extractPublicKey()).bytes);
    return MailKeys._(seed, pair, pub);
  }
}

class MailCrypto {
  static final _rng = Random.secure();

  static Future<SecretKey> _key(List<int> shared, List<int> eph, List<int> recipient) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: SecretKey(shared), nonce: [...eph, ...recipient], info: utf8.encode('peerx-mail'));

  /// Seals [plain] so only the holder of [recipientPub]'s private key opens it.
  static Future<Uint8List> seal(List<int> recipientPub, List<int> plain) async {
    if (recipientPub.length != 32) throw ArgumentError('key');
    final x = X25519();
    final eph = await x.newKeyPair();
    final ephPub = (await eph.extractPublicKey()).bytes;
    final shared = await x.sharedSecretKey(keyPair: eph, remotePublicKey: SimplePublicKey(recipientPub, type: KeyPairType.x25519));
    final key = await _key(await shared.extractBytes(), ephPub, recipientPub);
    final nonce = List<int>.generate(12, (_) => _rng.nextInt(256));
    final box = await AesGcm.with256bits().encrypt(plain, secretKey: key, nonce: nonce);
    return Uint8List.fromList([...ephPub, ...nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  /// Opens something sealed to [keys]. Throws if it was tampered with.
  static Future<Uint8List> open(MailKeys keys, List<int> sealed) async {
    if (sealed.length < 60) throw const FormatException('short');
    final eph = sealed.sublist(0, 32);
    final nonce = sealed.sublist(32, 44);
    final tag = sealed.sublist(sealed.length - 16);
    final ct = sealed.sublist(44, sealed.length - 16);
    final shared = await X25519().sharedSecretKey(keyPair: keys.pair, remotePublicKey: SimplePublicKey(eph, type: KeyPairType.x25519));
    final key = await _key(await shared.extractBytes(), eph, keys.publicKey);
    return Uint8List.fromList(await AesGcm.with256bits().decrypt(SecretBox(ct, nonce: nonce, mac: Mac(tag)), secretKey: key));
  }

  /// What goes inside a sealed mail: [u32 header length][header JSON][email].
  static Uint8List pack(Map<String, dynamic> head, List<int> raw) {
    final h = utf8.encode(jsonEncode(head));
    final out = BytesBuilder(copy: false)
      ..add([(h.length >> 24) & 255, (h.length >> 16) & 255, (h.length >> 8) & 255, h.length & 255])
      ..add(h)
      ..add(raw);
    return out.takeBytes();
  }

  static ({Map<String, dynamic> head, Uint8List raw}) unpack(Uint8List plain) {
    if (plain.length < 4) throw const FormatException('short');
    final hl = (plain[0] << 24) | (plain[1] << 16) | (plain[2] << 8) | plain[3];
    if (4 + hl > plain.length) throw const FormatException('bad');
    final head = jsonDecode(utf8.decode(plain.sublist(4, 4 + hl))) as Map<String, dynamic>;
    return (head: head, raw: Uint8List.sublistView(plain, 4 + hl));
  }
}
