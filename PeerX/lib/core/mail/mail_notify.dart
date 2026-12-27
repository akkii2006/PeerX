import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import '../notifications/notification_service.dart';
import 'mail_crypto.dart';
import 'mail_service.dart';

/// A PeerX Mail push: the server only ever sends a sealed "who · what"; it
/// is opened here, on the phone. Used by Android's background handler and
/// while the app is open (the iPhone's notification extension does the same
/// in Swift).
class MailNotify {
  static Future<({String title, String body, String rcpt})?> preview(Map<String, dynamic> shared, String sealedB64) async {
    try {
      final seed = base64Decode(shared['k'] as String);
      final pair = await X25519().newKeyPairFromSeed(seed);
      final pub = (await pair.extractPublicKey()).bytes;
      final keys = _Keys(seed, pair, pub);
      final text = utf8.decode(await MailCrypto.open(keys.asMailKeys(), base64Decode(sealedB64)));
      final parts = text.split('\n');
      return (title: parts.isNotEmpty && parts[0].isNotEmpty ? parts[0] : 'PeerX Mail', body: parts.length > 1 && parts[1].isNotEmpty ? parts[1] : 'New mail', rcpt: parts.length > 2 ? parts[2] : '');
    } catch (_) {
      return null;
    }
  }

  /// Shows a notification for new mail (Android, or the app in front).
  static Future<void> show(Map<String, dynamic> data) async {
    if (data['pxmail'] != 'new') return;
    final shared = await MailService.sharedPush();
    if (shared == null) return; // Mail isn't active on this phone
    final p = data['p'] is String ? await preview(shared, data['p'] as String) : null;
    final rcpt = (p?.rcpt ?? '').toLowerCase().replaceAll(RegExp(r'\+[^@]*@'), '@');
    final local = rcpt.split('@').first;
    final off = {for (final x in (shared['off'] as List? ?? const [])) '$x'};
    final quiet = {for (final x in (shared['quiet'] as List? ?? const [])) '$x'};
    if (off.contains(local)) return;
    final n = NotificationService();
    await n.init();
    await n.showMailNotification(
      title: p?.title ?? 'PeerX Mail',
      body: p?.body ?? 'New mail',
      sound: shared['snd'] as String? ?? 'mail_letter',
      quiet: quiet.contains(local),
    );
  }
}

class _Keys {
  _Keys(this.seed, this.pair, this.pub);
  final List<int> seed;
  final SimpleKeyPair pair;
  final List<int> pub;
  MailKeys asMailKeys() => MailKeys.forNotify(seed, pair, pub);
}
