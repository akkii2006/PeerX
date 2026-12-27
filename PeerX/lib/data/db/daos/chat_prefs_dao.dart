import 'package:drift/drift.dart';
import '../database.dart';

part 'chat_prefs_dao.g.dart';

@DriftAccessor(tables: [ChatPrefs])
class ChatPrefsDao extends DatabaseAccessor<AppDatabase> with _$ChatPrefsDaoMixin {
  ChatPrefsDao(super.db);

  Stream<List<ChatPref>> watchAll() => select(chatPrefs).watch();

  Stream<ChatPref?> watch(String conversationId) =>
      (select(chatPrefs)..where((p) => p.conversationId.equals(conversationId)))
          .watchSingleOrNull();

  Future<ChatPref?> get(String conversationId) =>
      (select(chatPrefs)..where((p) => p.conversationId.equals(conversationId)))
          .getSingleOrNull();

  /// Changes some settings for a chat, creating its row the first time.
  Future<void> change(String conversationId, ChatPrefsCompanion changes) async {
    await into(chatPrefs).insert(
      ChatPrefsCompanion.insert(conversationId: conversationId),
      mode: InsertMode.insertOrIgnore,
    );
    await (update(chatPrefs)..where((p) => p.conversationId.equals(conversationId)))
        .write(changes);
  }

  Future<void> remove(String conversationId) =>
      (delete(chatPrefs)..where((p) => p.conversationId.equals(conversationId))).go();
}
