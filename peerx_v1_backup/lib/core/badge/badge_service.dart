import 'package:app_badge_plus/app_badge_plus.dart';
import '../../data/db/database.dart';

/// Keeps the app-icon badge equal to the real number of unread messages, so
/// it clears when you've read everything instead of sticking at "1".
class BadgeService {
  static Future<void> sync() async {
    try {
      final unread = await database.messagesDao.getTotalUnread();
      await AppBadgePlus.updateBadge(unread);
    } catch (_) {}
  }
}
