import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import 'package:uuid/uuid.dart';
import 'package:cryptography/cryptography.dart';
import '../crypto/crypto_service.dart';
import 'identity_vault.dart';

class IdentityService {
  static final IdentityService _instance = IdentityService._internal();
  factory IdentityService() => _instance;
  IdentityService._internal();

  static const _keyDeviceId   = 'peerx_device_id';
  static const _keyPrivateKey = 'peerx_private_key';
  static const _keyPublicKey  = 'peerx_public_key';

  final _storage = const FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    // This-device-only for new items, so an identity can't be copied onto
    // another phone through a backup: one ID per device.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  final _crypto     = CryptoService();
  final _deviceInfo = DeviceInfoPlugin();

  String?        _deviceId;
  String?        _publicKey;
  SimpleKeyPair? _keyPair;

  // ── Init ────────────────────────────────────────────────────────────────────

  Future<void> init() async {
    String? privateKeyB64;
    try {
      _deviceId  = await _storage.read(key: _keyDeviceId);
      _publicKey = await _storage.read(key: _keyPublicKey);
      privateKeyB64 = await _storage.read(key: _keyPrivateKey);
    } catch (_) {
      // The saved identity can't be decrypted. This happens when Android
      // restores an old app backup onto a new install: the storage file comes
      // back but the key that locks it does not. Clear it and recover the
      // identity from the vault below instead of getting stuck at launch.
      _deviceId = _publicKey = privateKeyB64 = null;
      try {
        await _storage.deleteAll();
      } catch (_) {}
    }

    // The normal case: this install already has its identity.
    if (_deviceId != null && _publicKey != null && privateKeyB64 != null) {
      _keyPair = await _crypto.importKeyPair(privateKeyB64);
      await _backUpIfVaultEmpty();
      return;
    }

    // Nothing usable here: a first launch, or the app was deleted and
    // reinstalled. Before making a new identity, look for the one that
    // survived outside the app.
    if (await _restoreFromVault()) return;

    await _generateIdentity();
    await _backUpIfVaultEmpty();
  }

  /// Puts the identity somewhere it survives uninstalling. It only ever fills
  /// an empty vault: an identity already saved there is never overwritten.
  Future<void> _backUpIfVaultEmpty() async {
    if (_deviceId == null || _publicKey == null) return;
    final privateKeyB64 = await _storage.read(key: _keyPrivateKey);
    if (privateKeyB64 == null) return;

    final reading = await IdentityVault.read();
    if (!reading.available) return;       // can't tell what's there: leave it
    if (reading.identity != null) return; // already saved
    await IdentityVault.save(StoredIdentity(
      deviceId:   _deviceId!,
      publicKey:  _publicKey!,
      privateKey: privateKeyB64,
    ));
  }

  /// Brings back the identity that survived a reinstall. Returns false if
  /// there isn't a good one.
  Future<bool> _restoreFromVault() async {
    final reading = await IdentityVault.read();
    final saved   = reading.identity;
    if (saved == null || !await saved.isConsistent(_crypto)) return false;

    await _storage.write(key: _keyDeviceId,   value: saved.deviceId);
    await _storage.write(key: _keyPublicKey,  value: saved.publicKey);
    await _storage.write(key: _keyPrivateKey, value: saved.privateKey);
    _deviceId  = saved.deviceId;
    _publicKey = saved.publicKey;
    _keyPair   = await _crypto.importKeyPair(saved.privateKey);
    return true;
  }

  /// Loads an existing identity and never generates one. The background push
  /// handler uses this: a failed keychain read there must not be able to
  /// overwrite the real keys with a fresh identity.
  Future<bool> loadExisting() async {
    try {
      _deviceId  = await _storage.read(key: _keyDeviceId);
      _publicKey = await _storage.read(key: _keyPublicKey);
      final privateKeyB64 = await _storage.read(key: _keyPrivateKey);
      if (_deviceId == null || _publicKey == null || privateKeyB64 == null) {
        return false;
      }
      _keyPair = await _crypto.importKeyPair(privateKeyB64);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// For tests: act as a given identity without secure storage.
  void useForTesting({required String deviceId, required String publicKey, SimpleKeyPair? keyPair}) {
    _deviceId  = deviceId;
    _publicKey = publicKey;
    if (keyPair != null) _keyPair = keyPair;
  }

  /// Raw private key (base64). Only for the iOS notification extension's
  /// shared keychain snapshot.
  Future<String?> privateKeyB64() => _storage.read(key: _keyPrivateKey);

  // ── Getters ─────────────────────────────────────────────────────────────────

  /// Whether this phone's identity is loaded.
  bool get isReady => _deviceId != null && _keyPair != null;

  String get deviceId {
    assert(_deviceId != null, 'IdentityService not initialized');
    return _deviceId!;
  }

  String get publicKey {
    assert(_publicKey != null, 'IdentityService not initialized');
    return _publicKey!;
  }

  SimpleKeyPair get keyPair {
    assert(_keyPair != null, 'IdentityService not initialized');
    return _keyPair!;
  }

  /// Takes over another phone's PeerX ID and keys (moving to a new phone).
  /// Returns false if the keys don't belong together.
  Future<bool> importIdentity(StoredIdentity id) async {
    if (!await id.isConsistent(_crypto)) return false;
    await _storage.write(key: _keyDeviceId,   value: id.deviceId);
    await _storage.write(key: _keyPublicKey,  value: id.publicKey);
    await _storage.write(key: _keyPrivateKey, value: id.privateKey);
    _deviceId  = id.deviceId;
    _publicKey = id.publicKey;
    _keyPair   = await _crypto.importKeyPair(id.privateKey);
    try {
      await IdentityVault.save(id);
    } catch (_) {}
    return true;
  }

  /// A brand new ID and keys, as after a fresh install (the old phone, once
  /// the ID has moved away).
  Future<void> regenerate() async {
    await _generateIdentity();
    try {
      await IdentityVault.save(StoredIdentity(
        deviceId:   _deviceId!,
        publicKey:  _publicKey!,
        privateKey: (await _storage.read(key: _keyPrivateKey))!,
      ));
    } catch (_) {}
  }

  // ── Private ─────────────────────────────────────────────────────────────────

  Future<void> _generateIdentity() async {
    // 1. Random keypair
    _keyPair            = await _crypto.generateKeyPair();
    _publicKey          = await _crypto.exportPublicKey(_keyPair!);
    final privateKeyB64 = await _crypto.exportPrivateKey(_keyPair!);

    // 2. Device ID from a hardware salt and a random UUID
    final salt     = await _getHardwareSalt();
    final uuid     = const Uuid().v4();
    final hash     = sha256.convert(utf8.encode('$salt:$uuid'));
    _deviceId      = hash.toString().substring(0, 32);

    // 3. Persist to keychain
    await _storage.write(key: _keyDeviceId,   value: _deviceId);
    await _storage.write(key: _keyPublicKey,  value: _publicKey);
    await _storage.write(key: _keyPrivateKey, value: privateKeyB64);
  }

  Future<String> _getHardwareSalt() async {
    try {
      if (Platform.isAndroid) {
        final info = await _deviceInfo.androidInfo;
        return '${info.brand}:${info.model}:${info.id}';
      } else {
        final info = await _deviceInfo.iosInfo;
        return '${info.model}:${info.systemVersion}:${info.identifierForVendor}';
      }
    } catch (_) {
      return 'fallback-salt';
    }
  }
}