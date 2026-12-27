import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../data/db/database.dart';
import 'identity_service.dart';
import '../settings/settings_service.dart';

/// Keeps a snapshot in a keychain group shared with the iOS notification
/// extension, so it can decrypt a push and show the sender and message while
/// the app is closed. The snapshot holds the private key and each contact's
/// public key, name and status. It stays in the keychain, on this device.
///
/// Team ID and group name must match ios/NotificationService/NotificationService.swift
/// and the keychain-access-groups entitlements.
class SharedPushStore {
  SharedPushStore._();

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      groupId:       'F8WG3W8WKS.com.mistyozai.peerx.shared',
      accountName:   'peerx_shared',
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );
  static const _key = 'push_store';

  static StreamSubscription<List<Contact>>? _sub;
  static Timer? _debounce;

  /// Writes a fresh snapshot now, and again whenever contacts change.
  static void start() {
    if (!Platform.isIOS || _sub != null) return;
    SettingsService().onMuteChanged.listen((_) => sync());
    _sub = database.contactsDao.watchAllRows().listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 600), sync);
    });
  }

  static Future<void> sync() async {
    if (!Platform.isIOS) return;
    try {
      final priv = await IdentityService().privateKeyB64();
      if (priv == null) return;

      final contacts = await database.contactsDao.select(database.contacts).get();
      final snapshot = {
        'priv': priv,
        'muted': SettingsService().activeMutes(),
        'contacts': {
          for (final c in contacts)
            c.deviceId: {
              'pk':     c.publicKey,
              'name':   c.nickname,
              'status': c.status,
            },
        },
      };
      await _storage.write(key: _key, value: jsonEncode(snapshot));
    } catch (e) {
      print('[SharedPushStore] could not update: $e');
    }
  }
}
