import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'secure_options.dart';
import 'crypto_service.dart';

/// Encrypts message text before it is written to the phone's database, so the
/// database file alone (a backup, a copy of the phone's storage) doesn't
/// reveal conversations. The key lives in the phone's secure storage (the
/// keychain / Android Keystore) and never leaves it.
///
/// Rows saved before this existed are plain text. They are read as they are
/// and encrypted in the background, so nothing is lost or unreadable.
class LocalCrypt {
  LocalCrypt._();
  static LocalCrypt _instance = LocalCrypt._();
  factory LocalCrypt() => _instance;

  /// For tests: a copy that uses a given key and no secure storage.
  static void useKeyForTesting(SecretKey? key) {
    _instance = LocalCrypt._().._key = key;
  }

  // Starts with a control character, which nobody can type into a message, so
  // real text can never be mistaken for an encrypted value.
  static const _prefix = '\u0004enc1:';
  static const _keyName = 'peerx_local_key';

  final _crypto  = CryptoService();
  final _storage = const FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    // This device only: not carried onto another phone through a backup.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  SecretKey? _key;
  final _memo = <String, String>{}; // decrypted values, so lists stay fast

  /// Loads the key, creating it the first time. If this fails, the app keeps
  /// working: new text is simply stored as before.
  Future<void> init() async {
    try {
      var hex = await _storage.read(key: _keyName);
      if (hex == null) {
        final rng = Random.secure();
        hex = List.generate(32, (_) => rng.nextInt(256))
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        await _storage.write(key: _keyName, value: hex);
      }
      _key = SecretKey([
        for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
      ]);
    } catch (_) {
      _key = null;
    }
  }

  bool get ready => _key != null;

  /// The raw key, for sealing whole files on this phone (PeerX Mail keeps
  /// each email this way). Null if secure storage isn't available.
  Future<List<int>?> keyBytes() async => _key == null ? null : await _key!.extractBytes();

  static bool isEncrypted(String? value) => value != null && value.startsWith(_prefix);

  Future<String?> encrypt(String? plain) async {
    final key = _key;
    if (plain == null || key == null || isEncrypted(plain)) return plain;
    return _prefix + await _crypto.encrypt(plain, key);
  }

  Future<String?> decrypt(String? stored) async {
    if (stored == null || !isEncrypted(stored)) return stored; // older, plain row
    final cached = _memo[stored];
    if (cached != null) return cached;

    final key = _key;
    if (key == null) return '[unreadable message]';
    try {
      final plain = await _crypto.decrypt(stored.substring(_prefix.length), key);
      if (_memo.length > 4000) _memo.clear();
      _memo[stored] = plain;
      return plain;
    } catch (_) {
      return '[unreadable message]';
    }
  }
}
