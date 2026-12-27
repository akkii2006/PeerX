import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/messages/group_protocol.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/core/relay/relay_service.dart';
import 'package:peerx/data/db/database.dart';

// Who can do what, checked against the real database and handlers.
void main() {
  const me    = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const alice = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  const bob   = 'cccccccccccccccccccccccccccccccc';
  const eve   = 'dddddddddddddddddddddddddddddddd';
  const key   = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';
  const gid   = 'group-0001';

  late AppDatabase db;
  final relay = RelayService();

  setUp(() async {
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 5)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: me, publicKey: key);
    await db.contactsDao.upsertContact(ContactsCompanion.insert(
        deviceId: alice, publicKey: key, createdAt: 1, nickname: const Value('Alice')));
  });
  tearDown(() => db.close());

  GroupDefinition def({String owner = alice, int version = 1, List<String>? members, String name = 'Team'}) =>
      GroupDefinition(
        groupId: gid, name: name, ownerId: owner, version: version,
        members: [for (final id in members ?? [alice, me, bob]) GroupMemberInfo(id, key, null)],
      );

  Future<void> receive(String from, String note) => relay.debugReceiveControl(from, note);

  MessagesCompanion msg(String id, String conv, String from, {String text = 'hi'}) =>
      MessagesCompanion(
        conversationId: Value(conv), fromId: Value(from), ciphertext: const Value('x'),
        plaintext: Value(text), sentAt: Value(100), messageId: Value(id),
      );

  group('joining a group', () {
    test('a contact who owns the group can add me', () async {
      await receive(alice, groupDefinitionSignal(def()));
      final g = await db.groupsDao.getGroup(gid);
      expect(g!.name, 'Team');
      expect(g.status, 'active');
      expect(await db.groupsDao.isMember(gid, bob), isTrue);
    });

    test('a stranger cannot add me', () async {
      await receive(eve, groupDefinitionSignal(def(owner: eve, members: [eve, me])));
      expect(await db.groupsDao.getGroup(gid), isNull);
    });

    test('someone cannot create a group "owned" by somebody else', () async {
      await receive(alice, groupDefinitionSignal(def(owner: bob)));
      expect(await db.groupsDao.getGroup(gid), isNull);
    });

    test('a group that does not include me is ignored', () async {
      await receive(alice, groupDefinitionSignal(def(members: [alice, bob])));
      expect(await db.groupsDao.getGroup(gid), isNull);
    });

    test('a blocked contact cannot add me', () async {
      await db.contactsDao.setStatus(alice, 'blocked');
      await receive(alice, groupDefinitionSignal(def()));
      expect(await db.groupsDao.getGroup(gid), isNull);
    });
  });

  group('changing a group', () {
    setUp(() => receive(alice, groupDefinitionSignal(def())));

    test('only the owner can change it', () async {
      await db.contactsDao.upsertContact(ContactsCompanion.insert(
          deviceId: bob, publicKey: key, createdAt: 1));
      await receive(bob, groupDefinitionSignal(def(owner: bob, version: 2, name: 'Hijacked')));
      expect((await db.groupsDao.getGroup(gid))!.name, 'Team');
    });

    test('an older copy never overrides a newer one', () async {
      await receive(alice, groupDefinitionSignal(def(version: 5, name: 'Newer')));
      await receive(alice, groupDefinitionSignal(def(version: 3, name: 'Older')));
      expect((await db.groupsDao.getGroup(gid))!.name, 'Newer');
      await receive(alice, groupDefinitionSignal(def(version: 5, name: 'Replay')));
      expect((await db.groupsDao.getGroup(gid))!.name, 'Newer');
    });

    test('being removed ends my membership but keeps the chat', () async {
      await db.messagesDao.insertMessage(msg('keep', gid, alice));
      await receive(alice, groupDefinitionSignal(def(version: 2, members: [alice, bob])));
      expect((await db.groupsDao.getGroup(gid))!.status, 'left');
      expect(await db.messagesDao.getByMessageId('keep'), isNotNull);
    });

    test('a member leaving is removed from the list', () async {
      await receive(bob, groupLeaveSignal(gid));
      expect(await db.groupsDao.isMember(gid, bob), isFalse);
      // A stranger saying "I'm leaving" changes nothing.
      await receive(eve, groupLeaveSignal(gid));
      expect(await db.groupsDao.isMember(gid, alice), isTrue);
    });

    test('a contact\'s trusted key wins over the one in the list', () async {
      const trusted = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
      await db.contactsDao.updatePublicKey(alice, trusted);
      await receive(alice, groupDefinitionSignal(def(version: 2)));
      final members = await db.groupsDao.members(gid);
      expect(members.firstWhere((m) => m.deviceId == alice).publicKey, trusted);
    });
  });

  group('reactions, deletes and seen receipts', () {
    setUp(() async {
      await db.messagesDao.insertMessage(msg('m-mine', alice, me));
      await db.messagesDao.insertMessage(msg('m-theirs', alice, alice));
    });

    test('a reaction lands on a message in that conversation', () async {
      await receive(alice, reactSignal(messageId: 'm-mine', emoji: '👍'));
      expect(await db.reactionsDao.emojiOf('m-mine', alice), '👍');
    });

    test('a reaction cannot be aimed at someone else\'s conversation', () async {
      await db.messagesDao.insertMessage(msg('m-other', bob, bob));
      await receive(alice, reactSignal(messageId: 'm-other', emoji: '👍'));
      expect(await db.reactionsDao.emojiOf('m-other', alice), isNull);
    });

    test('only the author can delete a message for everyone', () async {
      // Alice tries to delete a message I wrote: refused.
      await receive(alice, deleteSignal(messageId: 'm-mine'));
      expect(isDeleted((await db.messagesDao.getByMessageId('m-mine'))!.plaintext), isFalse);
      // Alice deletes her own: done.
      await receive(alice, deleteSignal(messageId: 'm-theirs'));
      expect(isDeleted((await db.messagesDao.getByMessageId('m-theirs'))!.plaintext), isTrue);
    });

    test('group reactions and deletes need real membership', () async {
      await receive(alice, groupDefinitionSignal(def()));
      await db.messagesDao.insertMessage(msg('g-msg', gid, alice));

      await receive(eve, reactSignal(messageId: 'g-msg', emoji: '🙏', groupId: gid));
      expect(await db.reactionsDao.emojiOf('g-msg', eve), isNull);
      await receive(bob, reactSignal(messageId: 'g-msg', emoji: '🙏', groupId: gid));
      expect(await db.reactionsDao.emojiOf('g-msg', bob), '🙏');

      await receive(bob, deleteSignal(messageId: 'g-msg', groupId: gid)); // not the author
      expect(isDeleted((await db.messagesDao.getByMessageId('g-msg'))!.plaintext), isFalse);
      await receive(alice, deleteSignal(messageId: 'g-msg', groupId: gid)); // the author
      expect(isDeleted((await db.messagesDao.getByMessageId('g-msg'))!.plaintext), isTrue);
    });

    test('a seen receipt ticks only my own earlier messages', () async {
      // Alice has read up to the message I wrote.
      await receive(alice, seenSignal('m-mine'));
      expect((await db.messagesDao.getByMessageId('m-mine'))!.seenAt, isNotNull);

      // She cannot tick a message that is hers, or one from another chat.
      await receive(alice, seenSignal('m-theirs'));
      expect((await db.messagesDao.getByMessageId('m-theirs'))!.seenAt, isNull);
    });
  });
}
