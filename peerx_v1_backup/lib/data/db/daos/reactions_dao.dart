import 'package:drift/drift.dart';
import '../database.dart';

part 'reactions_dao.g.dart';

@DriftAccessor(tables: [Reactions, Messages])
class ReactionsDao extends DatabaseAccessor<AppDatabase> with _$ReactionsDaoMixin {
  ReactionsDao(super.db);

  /// Reactions on a conversation's messages, grouped by message.
  Stream<Map<String, List<Reaction>>> watchForConversation(String conversationId) {
    return customSelect(
      'SELECT r.* FROM reactions r '
      'JOIN messages m ON m.message_id = r.message_id '
      'WHERE m.conversation_id = ?1 ORDER BY r.at ASC',
      variables: [Variable.withString(conversationId)],
      readsFrom: {reactions, attachedDatabase.messages},
    ).watch().map((rows) {
      final out = <String, List<Reaction>>{};
      for (final row in rows) {
        final r = reactions.map(row.data);
        out.putIfAbsent(r.messageId, () => []).add(r);
      }
      return out;
    });
  }

  /// Sets one person's reaction on a message; an empty emoji removes it.
  Future<void> setReaction(String messageId, String reactorId, String emoji) async {
    if (emoji.isEmpty) {
      await (delete(reactions)
            ..where((r) => r.messageId.equals(messageId) & r.reactorId.equals(reactorId)))
          .go();
      return;
    }
    await into(reactions).insertOnConflictUpdate(ReactionsCompanion.insert(
      messageId: messageId,
      reactorId: reactorId,
      emoji:     emoji,
      at:        DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<String?> emojiOf(String messageId, String reactorId) async {
    final row = await (select(reactions)
          ..where((r) => r.messageId.equals(messageId) & r.reactorId.equals(reactorId)))
        .getSingleOrNull();
    return row?.emoji;
  }

  Future<void> deleteForMessage(String messageId) =>
      (delete(reactions)..where((r) => r.messageId.equals(messageId))).go();
}
