import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/data/db/daos/groups_dao.dart';
import 'package:peerx/data/db/database.dart';

void main() {
  setUp(() => LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3))));

  test('upgrading from the first version keeps every existing chat', () async {
    // A database exactly as the first release created it.
    final db = AppDatabase.forTesting(NativeDatabase.memory(setup: (raw) {
      raw.execute('''
        CREATE TABLE contacts (device_id TEXT NOT NULL, nickname TEXT NULL,
          public_key TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
          created_at INTEGER NOT NULL, PRIMARY KEY (device_id));
        CREATE TABLE messages (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
          conversation_id TEXT NOT NULL, from_id TEXT NOT NULL, ciphertext TEXT NOT NULL,
          plaintext TEXT NULL, sent_at INTEGER NOT NULL,
          delivered INTEGER NOT NULL DEFAULT 0 CHECK (delivered IN (0, 1)),
          read INTEGER NOT NULL DEFAULT 0 CHECK (read IN (0, 1)),
          message_id TEXT NOT NULL UNIQUE,
          is_queued INTEGER NOT NULL DEFAULT 0 CHECK (is_queued IN (0, 1)));
        CREATE TABLE peer_requests (id TEXT NOT NULL, from_device_id TEXT NOT NULL,
          received_at INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'pending', PRIMARY KEY (id));
        INSERT INTO contacts VALUES ('peer1', 'Rahul', 'key1', 'active', 100);
        INSERT INTO messages (conversation_id, from_id, ciphertext, plaintext, sent_at, message_id)
          VALUES ('peer1', 'peer1', 'x', 'hello from before the upgrade', 200, 'old-1');
        PRAGMA user_version = 1;
      ''');
    }));
    addTearDown(db.close);

    // Old data is intact and readable...
    expect((await db.contactsDao.getContact('peer1'))!.nickname, 'Rahul');
    final old = await db.messagesDao.getByMessageId('old-1');
    expect(old!.plaintext, 'hello from before the upgrade');
    expect(old.seenAt, isNull);

    // ...and the new features work on top of it.
    await db.reactionsDao.setReaction('old-1', 'peer1', '👍');
    expect(await db.reactionsDao.emojiOf('old-1', 'peer1'), '👍');
    await db.groupsDao.upsertGroup(GroupsCompanion.insert(
        id: 'g1', name: 'Team', ownerId: 'me', createdAt: 1));
    expect((await db.groupsDao.getGroup('g1'))!.name, 'Team');

    // Version 3: per-chat settings, call history, and the one-query chat list.
    await db.chatPrefsDao.change('peer1', const ChatPrefsCompanion(pinned: Value(true)));
    expect((await db.chatPrefsDao.get('peer1'))!.pinned, true);
    await db.callsDao.add(CallRecordsCompanion.insert(id: 'c1', peerId: 'peer1', outgoing: true, result: 'done', at: 300));
    expect(await db.callsDao.count(), 1);
    final summaries = await db.messagesDao.watchSummaries().first;
    expect(summaries.single.last.plaintext, 'hello from before the upgrade');
    expect(summaries.single.unread, 1);
  });

  group('current database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    MessagesCompanion msg(String id, String conv, String from, int at, {String? text}) =>
        MessagesCompanion(
          conversationId: Value(conv), fromId: Value(from), ciphertext: const Value('x'),
          plaintext: Value(text ?? 'text $id'), sentAt: Value(at), messageId: Value(id),
        );

    test('reactions: one per person, replaceable, removable, grouped by message', () async {
      await db.messagesDao.insertMessage(msg('m1', 'peer', 'me', 1));
      await db.messagesDao.insertMessage(msg('m2', 'peer', 'peer', 2));

      await db.reactionsDao.setReaction('m1', 'peer', '❤️');
      await db.reactionsDao.setReaction('m1', 'me', '😂');
      await db.reactionsDao.setReaction('m1', 'peer', '👍'); // replaces
      await db.reactionsDao.setReaction('m2', 'me', '🙏');

      final map = await db.reactionsDao.watchForConversation('peer').first;
      expect(map['m1']!.map((r) => r.emoji).toSet(), {'👍', '😂'});
      expect(map['m2']!.single.emoji, '🙏');

      await db.reactionsDao.setReaction('m1', 'peer', ''); // removes
      expect(await db.reactionsDao.emojiOf('m1', 'peer'), isNull);
      expect(await db.reactionsDao.emojiOf('m1', 'me'), '😂');

      // Reactions in another conversation don't leak in.
      expect((await db.reactionsDao.watchForConversation('other').first), isEmpty);
    });

    test('seen ticks cover everything I sent up to that point, once', () async {
      await db.messagesDao.insertMessage(msg('a', 'peer', 'me', 10));
      await db.messagesDao.insertMessage(msg('b', 'peer', 'me', 20));
      await db.messagesDao.insertMessage(msg('c', 'peer', 'me', 30));
      await db.messagesDao.insertMessage(msg('theirs', 'peer', 'peer', 15));

      await db.messagesDao.markSeenUpTo('peer', 'me', 20);

      expect((await db.messagesDao.getByMessageId('a'))!.seenAt, isNotNull);
      expect((await db.messagesDao.getByMessageId('b'))!.seenAt, isNotNull);
      expect((await db.messagesDao.getByMessageId('c'))!.seenAt, isNull);        // later
      expect((await db.messagesDao.getByMessageId('theirs'))!.seenAt, isNull);   // not mine

      expect((await db.messagesDao.latestFromOthers('peer', 'me'))!.messageId, 'theirs');
    });

    test('delete for me removes it; delete for everyone leaves a note', () async {
      await db.messagesDao.insertMessage(msg('x', 'peer', 'me', 1, text: 'secret'));
      await db.messagesDao.insertMessage(msg('y', 'peer', 'me', 2, text: 'also secret'));
      await db.reactionsDao.setReaction('x', 'peer', '👍');

      await db.messagesDao.deleteMessage('x');
      expect(await db.messagesDao.getByMessageId('x'), isNull);
      expect(await db.reactionsDao.emojiOf('x', 'peer'), isNull);

      await db.messagesDao.tombstone('y');
      final y = await db.messagesDao.getByMessageId('y');
      expect(isDeleted(y!.plaintext), isTrue);
      expect(messagePreview(y.plaintext), 'This message was deleted');
    });

    test('groups: members, key lookup, and the combined chat list', () async {
      await db.contactsDao.upsertContact(ContactsCompanion.insert(
          deviceId: 'peer', publicKey: 'k', createdAt: 5));
      await db.groupsDao.upsertGroup(GroupsCompanion.insert(
          id: 'g1', name: 'Team', ownerId: 'me', createdAt: 1));
      await db.groupsDao.replaceMembers('g1', [
        GroupMembersCompanion.insert(groupId: 'g1', deviceId: 'me', publicKey: 'mk'),
        GroupMembersCompanion.insert(groupId: 'g1', deviceId: 'stranger', publicKey: 'sk', name: const Value('Sam')),
      ]);

      expect(await db.groupsDao.isMember('g1', 'stranger'), isTrue);
      expect(await db.groupsDao.isMember('g1', 'nobody'), isFalse);
      expect(await db.groupsDao.keyForMember('stranger'), 'sk');

      // Replacing the list really replaces it.
      await db.groupsDao.replaceMembers('g1', [
        GroupMembersCompanion.insert(groupId: 'g1', deviceId: 'me', publicKey: 'mk'),
      ]);
      expect(await db.groupsDao.isMember('g1', 'stranger'), isFalse);

      // The most recently active conversation comes first, groups included.
      await db.messagesDao.insertMessage(msg('m', 'peer', 'peer', 500));
      await db.messagesDao.insertMessage(msg('n', 'g1', 'me', 900));
      final list = await db.groupsDao.watchChatList().first;
      expect(list.map((e) => '${e.isGroup ? 'g' : 'c'}:${e.id}').toList(), ['g:g1', 'c:peer']);

      // A group you left drops out of the list.
      await db.groupsDao.setStatus('g1', 'left');
      expect((await db.groupsDao.watchChatList().first).map((e) => e.id), ['peer']);
    });
  });
}
