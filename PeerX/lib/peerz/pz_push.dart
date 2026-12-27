import 'dart:convert';
import '../core/crypto/crypto_service.dart';
import '../core/notifications/notification_service.dart';
import '../core/settings/app_prefs.dart';
import '../core/settings/settings_service.dart';
import 'pz_client.dart' show pzNoteHead;
import 'pz_store.dart';

/// Android, app not running: a push for my PeerZ identity. Only the small
/// "tell me" notes make a notification. Nothing is stored here; the app does
/// that when it next connects and gets the same notes. Returns false when the
/// push is not for PeerZ.
Future<bool> showPzPush(Map<String, dynamic> data) async {
  try {
    await SettingsService().init();
    AppPrefs.instance.load();
    final pz = PeerZ.instance;
    await pz.load();
    final keys = pz.keys;
    final from = data['sender'] as String?;
    if (keys == null || from == null || data['to'] != keys.id) return false;
    final cipher = data['ciphertext'] as String?;
    final senderKey = (data['spk'] as String?) ?? pz.friends[from]?.key;
    if (cipher == null || senderKey == null || senderKey.isEmpty) return true;
    final crypto = CryptoService();
    final text = await crypto.decrypt(cipher, await crypto.deriveSharedSecret(keys.pair, senderKey));
    if (!text.startsWith(pzNoteHead)) return true;
    final j = jsonDecode(text.substring(pzNoteHead.length)) as Map<String, dynamic>;
    if (j['k'] != 'al') return true;
    final type = '${j['t']}';
    final about = '${j['i'] ?? ''}';
    if (!pz.allowsAlert(from, pzAlertKindOf(type) ?? type, postId: type == 'like' || type == 'comment' ? about : null)) return true;
    final known = pz.friends[from];
    final name = known != null && known.name.isNotEmpty ? known.name : '${j['n'] ?? 'Someone'}';
    final notifications = NotificationService();
    await notifications.init();
    await notifications.showPzNotification(peerId: from, body: PeerZBase.alertText(type, name, '${j['x'] ?? ''}'), target: PzTarget(type, about, from));
    return true;
  } catch (_) {
    return false;
  }
}
