import 'package:app_badge_plus/app_badge_plus.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../mail/mail_service.dart';
import '../notifications/notification_service.dart';
import '../notifications/notified_inbox.dart';

/// Keeps the app-icon badge equal to the real number of unread messages, so
/// it clears when you've read everything instead of sticking at "1".
class BadgeService {
  /// Called right after messages are read: the badge and the notifications
  /// for that chat go away at once, not only when the app is left.
  static Future<void> read(String conversationId) async {
    await sync();
    await NotificationService().clearFor(conversationId);
  }

  static bool _cleaned = false;

  static Future<void> sync() async {
    try {
      final me = IdentityService().deviceId;
      // Once a launch: unread messages that can never be opened are let go.
      if (!_cleaned && me.isNotEmpty) {
        _cleaned = true;
        await database.messagesDao.clearStrayUnread(me);
      }
      // Unread chats plus unread PeerX Mail (counted on this phone only).
      final unread = await database.messagesDao.getTotalUnread(me) + MailService.instance.unreadTotal;
      await AppBadgePlus.updateBadge(unread);
      await NotifiedInbox.saveBadge(unread);
    } catch (_) {}
  }
}
