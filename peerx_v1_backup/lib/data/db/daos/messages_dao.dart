import 'package:drift/drift.dart';
import '../../../core/attachments/attachment.dart';
import '../../../core/crypto/local_crypt.dart';
import '../../../core/messages/reply.dart';
import '../database.dart';

part 'messages_dao.g.dart';

@DriftAccessor(tables: [Messages])
class MessagesDao extends DatabaseAccessor<AppDatabase> with _$MessagesDaoMixin {
  MessagesDao(super.db);

  // Message text is stored encrypted (see LocalCrypt). These turn rows back
  // into readable ones for everything outside this class.
  Future<Message> _open(Message m) async =>
      m.copyWith(plaintext: Value(await LocalCrypt().decrypt(m.plaintext)));

  Future<List<Message>> _openAll(List<Message> rows) =>
      Future.wait(rows.map(_open));

  // ── Fetch ──────────────────────────────────────────────────────────────────

  Future<List<Message>> getMessages(String conversationId) async =>
      _openAll(await (select(messages)
            ..where((m) => m.conversationId.equals(conversationId))
            ..orderBy([(m) => OrderingTerm.asc(m.sentAt)]))
          .get());

  Stream<List<Message>> watchMessages(String conversationId) =>
      (select(messages)
            ..where((m) => m.conversationId.equals(conversationId))
            ..orderBy([(m) => OrderingTerm.asc(m.sentAt)]))
          .watch()
          .asyncMap(_openAll);

  // Last message per conversation for home screen preview
  Future<Message?> getLastMessage(String conversationId) async {
    final row = await (select(messages)
          ..where((m) => m.conversationId.equals(conversationId))
          ..orderBy([(m) => OrderingTerm.desc(m.sentAt)])
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : _open(row);
  }

  Future<int> getUnreadCount(String conversationId) async {
    final count = countAll(
      filter: messages.conversationId.equals(conversationId) &
      messages.read.equals(false) &
      messages.fromId.isNotValue('me'),
    );
    final query = selectOnly(messages)..addColumns([count]);
    final row   = await query.getSingle();
    return row.read(count) ?? 0;
  }

  Stream<Message?> watchLastMessage(String conversationId) =>
      (select(messages)
            ..where((m) => m.conversationId.equals(conversationId))
            ..orderBy([(m) => OrderingTerm.desc(m.sentAt)])
            ..limit(1))
          .watchSingleOrNull()
          .asyncMap((row) async => row == null ? null : _open(row));

  Stream<int> watchUnreadCount(String conversationId) {
    final count = countAll(
      filter: messages.conversationId.equals(conversationId) &
      messages.read.equals(false) &
      messages.fromId.isNotValue('me'),
    );
    final query = selectOnly(messages)..addColumns([count]);
    return query.watchSingle().map((row) => row.read(count) ?? 0);
  }

  Future<int> getTotalUnread() async {
    final count = countAll(filter: messages.read.equals(false));
    final query = selectOnly(messages)..addColumns([count]);
    final row   = await query.getSingle();
    return row.read(count) ?? 0;
  }

  Future<Message?> getByMessageId(String messageId) async {
    final row = await (select(messages)..where((m) => m.messageId.equals(messageId)))
        .getSingleOrNull();
    return row == null ? null : _open(row);
  }

  Future<bool> messageExists(String messageId) async {
    final result = await (select(messages)
      ..where((m) => m.messageId.equals(messageId)))
        .getSingleOrNull();
    return result != null;
  }

  // ── Insert ─────────────────────────────────────────────────────────────────

  Future<int> insertMessage(MessagesCompanion message) async {
    final text = message.plaintext.present
        ? await LocalCrypt().encrypt(message.plaintext.value)
        : null;
    return into(messages).insert(
      message.plaintext.present ? message.copyWith(plaintext: Value(text)) : message,
    );
  }

  // ── Update ─────────────────────────────────────────────────────────────────

  Future<void> markDelivered(String messageId) =>
      (update(messages)..where((m) => m.messageId.equals(messageId)))
          .write(const MessagesCompanion(
        delivered: Value(true),
        isQueued:  Value(false),
      ));

  Future<void> markUndelivered(String messageId) =>
      (update(messages)..where((m) => m.messageId.equals(messageId)))
          .write(const MessagesCompanion(
        delivered: Value(false),
        isQueued:  Value(true),
      ));

  Future<void> markRead(String conversationId) =>
      (update(messages)..where((m) =>
      m.conversationId.equals(conversationId) &
      m.read.equals(false)))
          .write(const MessagesCompanion(read: Value(true)));

  Future<void> savePlaintext(String messageId, String plaintext) async {
    final stored = await LocalCrypt().encrypt(plaintext);
    await (update(messages)..where((m) => m.messageId.equals(messageId)))
        .write(MessagesCompanion(plaintext: Value(stored)));
  }

  // ── Seen ticks ─────────────────────────────────────────────────────────────

  /// The other person has seen everything I sent up to [sentAtInclusive].
  Future<void> markSeenUpTo(String conversationId, String myId, int sentAtInclusive) =>
      (update(messages)
            ..where((m) =>
                m.conversationId.equals(conversationId) &
                m.fromId.equals(myId) &
                m.sentAt.isSmallerOrEqualValue(sentAtInclusive) &
                m.seenAt.isNull()))
          .write(MessagesCompanion(seenAt: Value(DateTime.now().millisecondsSinceEpoch)));

  /// The newest message in a conversation that someone else wrote.
  Future<Message?> latestFromOthers(String conversationId, String myId) async {
    final row = await (select(messages)
          ..where((m) => m.conversationId.equals(conversationId) & m.fromId.isNotValue(myId) & m.fromId.isNotValue('system'))
          ..orderBy([(m) => OrderingTerm.desc(m.sentAt)])
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : _open(row);
  }

  // ── Deleting a single message ──────────────────────────────────────────────

  /// Removes a message from this phone only.
  Future<void> deleteMessage(String messageId) async {
    final m = await getByMessageId(messageId);
    if (m == null) return;
    await deleteAttachmentFile(m.plaintext);
    await (delete(messages)..where((r) => r.messageId.equals(messageId))).go();
    await (delete(db.reactions)..where((r) => r.messageId.equals(messageId))).go();
  }

  /// "Deleted for everyone": the message stays as a note so the chat still
  /// reads in order, but its content and file are gone.
  Future<void> tombstone(String messageId) async {
    final m = await getByMessageId(messageId);
    if (m == null) return;
    await deleteAttachmentFile(m.plaintext);
    await savePlaintext(messageId, deletedMarker);
    await (delete(db.reactions)..where((r) => r.messageId.equals(messageId))).go();
  }

  /// Encrypts rows saved before encryption existed. Safe to run any number of
  /// times; it only touches rows that are still plain text.
  Future<int> encryptLegacyRows() async {
    if (!LocalCrypt().ready) return 0;
    final rows = await (select(messages)..where((m) => m.plaintext.isNotNull())).get();
    var done = 0;
    for (final m in rows) {
      if (LocalCrypt.isEncrypted(m.plaintext)) continue;
      final stored = await LocalCrypt().encrypt(m.plaintext);
      await (update(messages)..where((r) => r.id.equals(m.id)))
          .write(MessagesCompanion(plaintext: Value(stored)));
      done++;
    }
    return done;
  }

  // ── Delete ─────────────────────────────────────────────────────────────────

  Future<void> deleteConversation(String conversationId) async {
    // Photos and files are stored on disk; remove them with the messages.
    final rows = await getMessages(conversationId);
    for (final m in rows) {
      await deleteAttachmentFile(m.plaintext);
    }
    await (delete(messages)
          ..where((m) => m.conversationId.equals(conversationId)))
        .go();
  }
}