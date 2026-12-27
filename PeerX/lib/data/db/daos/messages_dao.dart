import 'package:drift/drift.dart';
import '../../../core/attachments/attachment.dart';
import '../../../core/crypto/local_crypt.dart';
import '../../../core/messages/reply.dart';
import '../database.dart';
import '../../../core/calls/voicemail.dart';

part 'messages_dao.g.dart';

/// A chat's newest message and how many are unread.
class ChatSummary {
  final Message last;
  final int unread;
  const ChatSummary(this.last, this.unread);
}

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

  /// The newest [limit] messages of a chat, newest first (for a list that
  /// starts at the bottom and loads older ones as you scroll up).
  Stream<List<Message>> watchRecent(String conversationId, int limit) =>
      (select(messages)
            ..where((m) => m.conversationId.equals(conversationId))
            ..orderBy([(m) => OrderingTerm.desc(m.sentAt), (m) => OrderingTerm.desc(m.id)])
            ..limit(limit))
          .watch()
          .asyncMap(_openAll);

  /// The latest message and unread count of every chat, in one query. The
  /// chat list uses this instead of watching each chat separately.
  Stream<List<ChatSummary>> watchSummaries() {
    return customSelect(
      'SELECT m.*, x.unread AS unread_count FROM messages m JOIN ('
      '  SELECT conversation_id AS cid, MAX(sent_at) AS t,'
      '         SUM(CASE WHEN read = 0 THEN 1 ELSE 0 END) AS unread'
      '  FROM messages GROUP BY conversation_id'
      ') x ON m.conversation_id = x.cid AND m.sent_at = x.t',
      readsFrom: {messages},
    ).watch().asyncMap((rows) async {
      final out = <String, ChatSummary>{};
      for (final r in rows) {
        final m = messages.map(r.data);
        if (out.containsKey(m.conversationId)) continue;
        out[m.conversationId] = ChatSummary(await _open(m), r.read<int>('unread_count'));
      }
      return out.values.toList();
    });
  }

  /// Recent messages of a chat, oldest first, for media, links and files.
  Future<List<Message>> recentForBrowsing(String conversationId, {int limit = 600}) async {
    final rows = await (select(messages)
          ..where((m) => m.conversationId.equals(conversationId))
          ..orderBy([(m) => OrderingTerm.desc(m.sentAt)])
          ..limit(limit))
        .get();
    return (await _openAll(rows)).reversed.toList();
  }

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

  /// Unread messages in the chats the list shows (not hidden ones), never
  /// counting my own. The same rule as the Chats badge, so the two agree and
  /// a message nobody can open never keeps a badge up.
  Future<int> getTotalUnread([String me = '']) async {
    final row = await customSelect(
      'SELECT COUNT(*) AS n FROM messages m WHERE m.read = 0 '
      "AND m.from_id NOT IN ('me', ?1) AND m.conversation_id != ?1 "
      "AND (m.conversation_id IN (SELECT device_id FROM contacts WHERE status = 'active') "
      "  OR m.conversation_id IN (SELECT id FROM groups WHERE status = 'active')) "
      'AND m.conversation_id NOT IN (SELECT conversation_id FROM chat_prefs WHERE hidden = 1)',
      variables: [Variable.withString(me)],
      readsFrom: {messages},
    ).getSingle();
    return row.read<int>('n');
  }

  /// Marks as read what can never be opened: my own messages, the chat with
  /// myself, and chats whose person or group is gone (removed, blocked, left,
  /// or never there). Only older ones, so nothing arriving right now (a group
  /// whose details are still on the way) is touched. Returns how many.
  Future<int> clearStrayUnread(String me, {int? nowMs}) {
    final cutoff = (nowMs ?? DateTime.now().millisecondsSinceEpoch) - 10 * 60 * 1000;
    return customUpdate(
      'UPDATE messages SET read = 1 WHERE read = 0 AND ('
      "  from_id IN ('me', ?1) OR conversation_id = ?1 OR ("
      '    sent_at < ?2 '
      "    AND conversation_id NOT IN (SELECT device_id FROM contacts WHERE status NOT IN ('removed', 'blocked')) "
      "    AND conversation_id NOT IN (SELECT id FROM groups WHERE status = 'active') "
      "    AND conversation_id NOT IN (SELECT from_device_id FROM peer_requests WHERE status = 'pending')))",
      variables: [Variable.withString(me), Variable.withInt(cutoff)],
      updates: {messages},
      updateKind: UpdateKind.update,
    );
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
    final row = await into(messages).insert(
      message.plaintext.present ? message.copyWith(plaintext: Value(text)) : message,
    );
    // A voicemail is also listed under Calls (never throws).
    if (message.plaintext.present) {
      Voicemails.instance.noticeSaved(
        plaintext: message.plaintext.value,
        fromId: message.fromId.present ? message.fromId.value : null,
        messageId: message.messageId.present ? message.messageId.value : null,
        at: message.sentAt.present ? message.sentAt.value : null,
      );
    }
    return row;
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

  /// Marks the newest message from someone else as unread again.
  Future<void> markUnread(String conversationId, String myId) async {
    final row = await (select(messages)
          ..where((m) => m.conversationId.equals(conversationId) & m.fromId.isNotValue(myId) & m.fromId.isNotValue('system'))
          ..orderBy([(m) => OrderingTerm.desc(m.sentAt)])
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return;
    await (update(messages)..where((m) => m.id.equals(row.id)))
        .write(const MessagesCompanion(read: Value(false)));
  }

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