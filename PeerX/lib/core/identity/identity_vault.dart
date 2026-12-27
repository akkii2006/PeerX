import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import '../crypto/crypto_service.dart';

/// The identity as stored outside the app, where it survives uninstalling.
class StoredIdentity {
  final String deviceId;
  final String publicKey;
  final String privateKey;
  const StoredIdentity({
    required this.deviceId,
    required this.publicKey,
    required this.privateKey,
  });

  String toJson() => jsonEncode({
        'v':    1,
        'id':   deviceId,
        'pub':  publicKey,
        'priv': privateKey,
      });

  static StoredIdentity? fromJson(String s) {
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      return StoredIdentity(
        deviceId:   j['id']   as String,
        publicKey:  j['pub']  as String,
        privateKey: j['priv'] as String,
      );
    } catch (_) {
      return null;
    }
  }

  /// True only if the private key really produces the public key and the ID
  /// has the right shape. A damaged copy must never replace a good identity.
  Future<bool> isConsistent(CryptoService crypto) async {
    try {
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(deviceId)) return false;
      final pair = await crypto.importKeyPair(privateKey);
      return await crypto.exportPublicKey(pair) == publicKey;
    } catch (_) {
      return false;
    }
  }
}

/// What the vault said.
class VaultReading {
  /// False when there is no vault here (iPhone, or no Google Play Services) or
  /// it couldn't be read. We then know nothing about what it holds.
  final bool available;

  /// The saved identity, or null if the vault answered and is empty.
  final StoredIdentity? identity;
  const VaultReading({required this.available, this.identity});
}

/// Android only: Google's Block Store, which survives the app being deleted.
/// (On iPhone the keychain already does that.)
class IdentityVault {
  IdentityVault._();
  static const _channel = MethodChannel('peerx/blockstore');

  static Future<VaultReading> read() async {
    return const VaultReading(available: false); // not used any more
  }

  static Future<VaultReading> _unusedRead() async {
    if (!Platform.isAndroid) return const VaultReading(available: false);

    // A fresh install must not decide "no saved identity" because of a
    // momentary hiccup, so ask a few times.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final raw = await _channel.invokeMethod<String>('load');
        if (raw == null || raw.isEmpty) return const VaultReading(available: true);
        final identity = StoredIdentity.fromJson(raw);
        // Something is there but we can't read it: treat as unknown, not empty.
        return identity == null
            ? const VaultReading(available: false)
            : VaultReading(available: true, identity: identity);
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
    return const VaultReading(available: false);
  }

  static Future<bool> save(StoredIdentity identity) async {
    return false; // not used any more
  }

  static Future<bool> _unusedSave(StoredIdentity identity) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('save', identity.toJson()) ?? false;
    } catch (_) {
      return false;
    }
  }
}
