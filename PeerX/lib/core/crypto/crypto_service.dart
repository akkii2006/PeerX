import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:peerx/core/worker/bg.dart';

class CryptoService {
  static final CryptoService _instance = CryptoService._internal();
  factory CryptoService() => _instance;
  CryptoService._internal();

  final _x25519 = X25519();
  final _aesGcm = AesGcm.with256bits();

  // ── Key Generation ──────────────────────────────────────────────────────────

  Future<SimpleKeyPair> generateKeyPair() async {
    return await _x25519.newKeyPair();
  }

  Future<String> exportPublicKey(SimpleKeyPair keyPair) async {
    final publicKey = await keyPair.extractPublicKey();
    return base64Encode(publicKey.bytes);
  }

  Future<String> exportPrivateKey(SimpleKeyPair keyPair) async {
    final bytes = await keyPair.extractPrivateKeyBytes();
    return base64Encode(bytes);
  }

  Future<SimpleKeyPair> importKeyPair(String privateKeyB64) async {
    final privateBytes = base64Decode(privateKeyB64);
    return await _x25519.newKeyPairFromSeed(privateBytes);
  }

  SimplePublicKey importPublicKey(String publicKeyB64) {
    final bytes = base64Decode(publicKeyB64);
    return SimplePublicKey(bytes, type: KeyPairType.x25519);
  }

  // ── Shared Secret ───────────────────────────────────────────────────────────

  // Working a key out is slow, and the same contact's key is needed for every
  // message to or from them. Kept in memory only, never written anywhere, and
  // goes with the key pair it belongs to (a new identity starts empty).
  Expando<Map<String, SecretKey>> _secrets = Expando();

  /// Forgets every worked-out key.
  void forgetSecrets() => _secrets = Expando();

  Future<SecretKey> deriveSharedSecret(
    SimpleKeyPair ourKeyPair,
    String theirPublicKeyB64,
  ) async {
    final mine = _secrets[ourKeyPair] ??= <String, SecretKey>{};
    final hit = mine[theirPublicKeyB64];
    if (hit != null) return hit;
    final key = await _derive(ourKeyPair, theirPublicKeyB64);
    if (mine.length > 2000) mine.clear();
    mine[theirPublicKeyB64] = key;
    return key;
  }

  Future<SecretKey> _derive(
    SimpleKeyPair ourKeyPair,
    String theirPublicKeyB64,
  ) async {
    final theirPublicKey = importPublicKey(theirPublicKeyB64);
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: ourKeyPair,
      remotePublicKey: theirPublicKey,
    );
    // Derive a 256-bit AES key from the shared secret
    final sharedBytes = await sharedSecret.extractBytes();
    return SecretKey(sharedBytes);
  }

  // ── Relay Handshake Proof ───────────────────────────────────────────────────
  // Proves to the relay that we own our private key, so nobody else can claim
  // our device ID. Must match PeerX-relay/src/auth.ts.

  Future<String> signChallenge({
    required SimpleKeyPair ourKeyPair,
    required String serverKeyB64,
    required String nonce,
    required String deviceId,
  }) async {
    final dh = await _x25519.sharedSecretKey(
      keyPair:         ourKeyPair,
      remotePublicKey: importPublicKey(serverKeyB64),
    );
    final mac = await Hmac.sha256().calculateMac(
      utf8.encode('peerx-auth-v1|$nonce|$deviceId'),
      secretKey: dh,
    );
    return base64Encode(mac.bytes);
  }

  // ── Encrypt ─────────────────────────────────────────────────────────────────

  Future<String> encrypt(String plaintext, SecretKey key) =>
      encryptBytes(Uint8List.fromList(utf8.encode(plaintext)), key);

  /// Encrypts raw bytes into one base64 blob: nonce | ciphertext | mac.
  /// Big payloads (attachments) run in a separate isolate so the UI doesn't
  /// freeze while a few MB are encrypted in pure Dart.
  Future<String> encryptBytes(Uint8List data, SecretKey key) async {
    if (data.length < _isolateThreshold) return _encryptRaw(data, await key.extractBytes());
    final keyBytes = await key.extractBytes();
    return bg(() => _encryptRaw(data, keyBytes));
  }

  // ── Decrypt ─────────────────────────────────────────────────────────────────

  Future<String> decrypt(String ciphertextB64, SecretKey key) async =>
      utf8.decode(await decryptBytes(ciphertextB64, key));

  Future<Uint8List> decryptBytes(String ciphertextB64, SecretKey key) async {
    final keyBytes = await key.extractBytes();
    if (ciphertextB64.length < _isolateThreshold) return _decryptRaw(ciphertextB64, keyBytes);
    return bg(() => _decryptRaw(ciphertextB64, keyBytes));
  }

  static const _isolateThreshold = 64 * 1024;
  static const _nonceLen = 12;
  static const _macLen   = 16;

  // Top-level-safe statics so they can run inside Isolate.run.
  static Future<String> _encryptRaw(Uint8List data, List<int> keyBytes) async {
    final aes   = AesGcm.with256bits();
    final nonce = aes.newNonce();
    final box   = await aes.encrypt(data, secretKey: SecretKey(keyBytes), nonce: nonce);
    final out   = BytesBuilder(copy: false)
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return base64Encode(out.takeBytes());
  }

  static Future<Uint8List> _decryptRaw(String ciphertextB64, List<int> keyBytes) async {
    final combined = base64Decode(ciphertextB64);
    final box = SecretBox(
      combined.sublist(_nonceLen, combined.length - _macLen),
      nonce: combined.sublist(0, _nonceLen),
      mac:   Mac(combined.sublist(combined.length - _macLen)),
    );
    final plain = await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(keyBytes));
    return Uint8List.fromList(plain);
  }
}
