import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';

/// PeerX Cloud in the iPhone Files app (ios/CloudFiles). The account secret
/// and server address go into the keychain group only PeerX and its own
/// extensions can read; it never leaves the phone. Logging out removes it,
/// and PeerX Cloud leaves Files.
class CloudFilesBridge {
  CloudFilesBridge._();

  static const _channel = MethodChannel('peerx/cloudfiles');
  static const _storage = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(
      groupId: 'F8WG3W8WKS.com.mistyozai.peerx.shared',
      accountName: 'peerx_shared',
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );
  static const _key = 'cloud_files';

  static bool get _on => Platform.isIOS;

  /// Logged in: share the account with Files and show it there (as "PeerX
  /// Cloud", which also puts back the plain name if an older build had the
  /// storage in it).
  static Future<void> loggedIn(String seedB64, String base) async {
    if (!_on) return;
    try {
      await _storage.write(key: _key, value: jsonEncode({'seed': seedB64, 'base': base}));
      await _channel.invokeMethod('show', {'name': 'PeerX Cloud'});
    } catch (_) {}
  }

  /// Logged out: Files forgets PeerX Cloud.
  static Future<void> loggedOut() async {
    if (!_on) return;
    try {
      await _channel.invokeMethod('hide');
      await _storage.delete(key: _key);
    } catch (_) {}
  }

  /// Something changed in the app: Files looks again.
  static Future<void> changed() async {
    if (!_on) return;
    try {
      await _channel.invokeMethod('changed');
    } catch (_) {}
  }
}
