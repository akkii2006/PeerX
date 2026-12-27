import 'package:drift/drift.dart' show Value;
import '../../data/db/database.dart';
import '../badge/badge_service.dart';
import '../identity/identity_service.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';

/// Small actions on a whole chat, used from the chat list, the chat screen
/// and the info pages so they behave the same everywhere.
abstract final class ChatActions {
  static Future<void> setPinned(String id, bool v) => database.chatPrefsDao.change(
        id,
        ChatPrefsCompanion(pinned: Value(v), pinnedAt: Value(v ? DateTime.now().millisecondsSinceEpoch : null)),
      );

  static Future<void> setArchived(String id, bool v) =>
      database.chatPrefsDao.change(id, ChatPrefsCompanion(archived: Value(v)));

  static Future<void> setFavourite(String id, bool v) =>
      database.chatPrefsDao.change(id, ChatPrefsCompanion(favourite: Value(v)));

  static Future<void> markRead(String id, {bool isGroup = false}) async {
    await database.messagesDao.markRead(id);
    if (!isGroup) RelayService().markSeen(id);
    BadgeService.read(id);
  }

  static Future<void> markUnread(String id) async {
    await database.messagesDao.markUnread(id, IdentityService().deviceId);
    BadgeService.sync();
  }

  static bool isMuted(String id) => SettingsService().isMuted(id);

  /// [until] null unmutes; -1 mutes until turned back on.
  static Future<void> mute(String id, int? until) => SettingsService().setMute(id, until);

  /// Deletes the messages here; a contact stays in your contacts.
  static Future<void> deleteChat(String id, {bool isGroup = false}) async {
    await database.messagesDao.deleteConversation(id);
    if (!isGroup) await database.contactsDao.setStatus(id, 'saved');
    BadgeService.sync();
  }

  static Future<void> clearChat(String id) async {
    await database.messagesDao.deleteConversation(id);
    BadgeService.sync();
  }

  static Future<void> removeContact(String id) async {
    await database.messagesDao.deleteConversation(id);
    await database.contactsDao.setStatus(id, 'removed');
    RelayService().refreshSubscriptions();
    BadgeService.sync();
  }

  static Future<void> blockContact(String id) async {
    await database.requestsDao.blockDevice(id);
    await database.contactsDao.blockContact(id);
    RelayService().refreshSubscriptions();
  }
}
