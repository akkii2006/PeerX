import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/relay/relay_service.dart';
import 'package:peerx/data/db/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/crypto_service.dart';
import 'package:peerx/core/notifications/notified_inbox.dart';
import 'package:peerx/core/notifications/push_preview.dart';
import 'package:peerx/core/messages/group_protocol.dart';
import 'package:peerx/peerz/pz_avatar.dart';

void main() {
  group('keys are worked out once', () {
    test('same key back, and still decrypts both ways', () async {
      final c = CryptoService();
      final a = await c.generateKeyPair(), b = await c.generateKeyPair();
      final aPub = await c.exportPublicKey(a), bPub = await c.exportPublicKey(b);
      final k1 = await c.deriveSharedSecret(a, bPub);
      final k2 = await c.deriveSharedSecret(a, bPub);
      expect(identical(k1, k2), true);
      final msg = await c.encrypt('hello', k1);
      expect(await c.decrypt(msg, await c.deriveSharedSecret(b, aPub)), 'hello');
      // A different key pair of mine gets its own.
      final other = await c.generateKeyPair();
      expect(identical(await c.deriveSharedSecret(other, bPub), k1), false);
      c.forgetSecrets();
      expect(identical(await c.deriveSharedSecret(a, bPub), k1), false);
    });
  });

  group('notification previews', () {
    test('files say what they are', () {
      expect(attachmentPushPreview(kind: 'image', name: 'a.jpg'), '📷 Sent a photo');
      expect(attachmentPushPreview(kind: 'video', name: 'a.mp4'), '🎥 Sent a video');
      expect(attachmentPushPreview(kind: 'audio', name: 'v.m4a'), '🎤 Sent a voice message');
      expect(attachmentPushPreview(kind: 'image', name: 'sticker_12.png'), 'Sent a sticker');
      expect(attachmentPushPreview(kind: 'file', name: 'plan.pdf'), '📎 Sent a file: plan.pdf');
    });
    test('group ones keep the group so the title is right', () {
      final p = attachmentPushPreview(kind: 'image', name: 'a.jpg', groupId: 'group-1234');
      final g = parseGroupMessage(p)!;
      expect(g.groupId, 'group-1234');
      expect(g.text, '📷 Sent a photo');
    });
    test('long texts are cut short enough to fit', () {
      final long = 'word ' * 2000;
      final p = pushPreview(long);
      expect(p.length, lessThanOrEqualTo(201));
      expect(p.endsWith('…'), true);
      final g = pushPreview(wrapGroupMessage(groupId: 'group-1234', messageId: 'm1', text: long));
      expect(parseGroupMessage(g)!.text.length, lessThanOrEqualTo(201));
    });
  });

  group('messages a notification brought', () {
    late Directory tmp;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('inbox');
      NotifiedInbox.folder = () async => tmp;
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('kept encrypted, handed back oldest first, then forgotten', () async {
      await NotifiedInbox.add(from: 'a', messageId: 'm-2', sentAt: 20, payload: 'CIPHER2');
      await NotifiedInbox.add(from: 'a', messageId: 'm-1', sentAt: 10, payload: 'CIPHER1');
      await NotifiedInbox.add(from: 'a', messageId: '../evil', sentAt: 5, payload: 'x');
      final got = await NotifiedInbox.take();
      expect(got.map((m) => m.messageId), ['m-1', 'm-2']);
      expect(got.first.payload, 'CIPHER1');
      expect(await NotifiedInbox.take(), isEmpty);
    });
  });

  group('avatars', () {
    test('an avatar with no new parts is exactly what older builds expect', () {
      final a = AvatarCfg.random(3);
      expect((AvatarCfg.parse(a.toJson())!.v), a.v);
      expect(a.toJson().split(',').length, AvatarCfg.baseLength);
    });
    test('old 15-part avatars still load, and default avatars did not change', () {
      final old = AvatarCfg.parse('[1,2,3,4,5,6,1,2,3,1,1,1,1,1,1]')!;
      expect(old.v.length, AvatarCfg.fields.length);
      expect(old.v.sublist(15), everyElement(0));
      // The same name draws the same face as before (first parts from the old ranges).
      final f = AvatarCfg.fromName('amy');
      expect(f[3], lessThan(12));
      expect(f[12], lessThan(8));
    });
    test('new parts and custom colours round trip', () {
      final a = AvatarCfg.random(1).with_(17, 3).with_(4, AvatarCfg.customBase + 200).with_(20, 5);
      final back = AvatarCfg.parse(a.toJson())!;
      expect(back.v, a.v);
      expect(back[4], AvatarCfg.customBase + 200);
      // A custom value on a part that is not a colour is pulled back in.
      expect(AvatarCfg.parse(a.with_(3, 1100).toJson())![3], AvatarCfg.counts[3] - 1);
    });
    test('shuffle always makes something valid', () {
      for (var i = 0; i < 50; i++) {
        final a = AvatarCfg.shuffle();
        expect(AvatarCfg.parse(a.toJson())!.v, a.v);
      }
    });
  });

  test('a message from a notification is in the chat before connecting, once', () async {
    final tmp = Directory.systemTemp.createTempSync('inbox2');
    NotifiedInbox.folder = () async => tmp;
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 5)));
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    final c = CryptoService();
    final mine = await c.generateKeyPair(), theirs = await c.generateKeyPair();
    final myPub = await c.exportPublicKey(mine), theirPub = await c.exportPublicKey(theirs);
    const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', alice = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    IdentityService().useForTesting(deviceId: me, publicKey: myPub, keyPair: mine);
    await db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: alice, publicKey: theirPub, createdAt: 1));
    final cipher = await c.encrypt('see you at 6', await c.deriveSharedSecret(theirs, myPub));

    await NotifiedInbox.add(from: alice, messageId: 'msg-1', sentAt: 1000, payload: cipher);
    await RelayService().takeNotified();
    var rows = await db.messagesDao.getByMessageId('msg-1');
    expect(rows?.plaintext, 'see you at 6');
    expect(rows?.conversationId, alice);

    // The relay's own copy arrives later: seen as a copy, not added again.
    await NotifiedInbox.add(from: alice, messageId: 'msg-1', sentAt: 1000, payload: cipher);
    await RelayService().takeNotified();
    final all = await (db.select(db.messages)).get();
    expect(all.where((m) => m.messageId == 'msg-1').length, 1);
    await db.close();
    tmp.deleteSync(recursive: true);
  });
}
