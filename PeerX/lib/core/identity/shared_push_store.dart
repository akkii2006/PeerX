import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import '../../data/db/database.dart';
import 'identity_service.dart';
import '../../peerz/pz_store.dart';
import '../notifications/sounds.dart';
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
    aOptions: pxAndroidSecure,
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
    // Group names too, so a group message can be titled with its group.
    database.select(database.groups).watch().listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 600), sync);
    });
  }

  /// The contacts saved in the keychain snapshot, for restoring after a
  /// reinstall (the keychain survives deleting the app).
  static Future<List<Map<String, dynamic>>> savedContacts() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return const [];
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final m = j['contacts'] as Map<String, dynamic>? ?? {};
      return [
        for (final e in m.entries)
          {'i': e.key, ...(e.value as Map<String, dynamic>)},
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> sync() async {
    if (!Platform.isIOS) return;
    try {
      final priv = await IdentityService().privateKeyB64();
      if (priv == null) return;

      final contacts = await database.contactsDao.select(database.contacts).get();
      final groups = await database.select(database.groups).get();
      final snapshot = {
        'priv': priv,
        'muted': SettingsService().activeMutes(),
        'hide': SettingsService().rawString('app_lock_on') == '1', // the app lock hides names and text
        'snd': Sounds.app,
        'pzsnd': Sounds.pz,
        'pzn': SettingsService().rawString('pz_notif') != '0', // PeerZ notifications on
        // PeerZ has its own ID and key: the extension needs them for its pushes.
        'pz': PeerZ.instance.pushSnapshot(),
        'groups': {
          for (final g in groups) g.id: {'name': g.name, 'status': g.status, 'snd': Sounds.chatChoice(g.id)},
        },
        'contacts': {
          for (final c in contacts)
            c.deviceId: {
              'pk':     c.publicKey,
              'name':   c.nickname,
              'status': c.status,
              'snd': Sounds.chatChoice(c.deviceId),
            },
        },
      };
      await _storage.write(key: _key, value: jsonEncode(snapshot));
    } catch (_) {}
  }
}
