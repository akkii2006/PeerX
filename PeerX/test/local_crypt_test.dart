import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/data/db/database.dart';

void main() {
  final key      = SecretKey(List.filled(32, 7));
  final otherKey = SecretKey(List.filled(32, 9));

  group('LocalCrypt', () {
    setUp(() => LocalCrypt.useKeyForTesting(key));

    test('round trips, and what is stored does not contain the text', () async {
      final stored = (await LocalCrypt().encrypt('meet me at the usual place'))!;
      expect(LocalCrypt.isEncrypted(stored), isTrue);
      expect(stored.contains('usual place'), isFalse);
      expect(await LocalCrypt().decrypt(stored), 'meet me at the usual place');
    });

    test('plain rows from before encryption still read, unchanged', () async {
      expect(await LocalCrypt().decrypt('an old message'), 'an old message');
      expect(await LocalCrypt().decrypt(null), isNull);
    });

    test('text that merely looks like the marker is not mistaken for encrypted', () async {
      final stored = (await LocalCrypt().encrypt('enc1:not really'))!;
      expect(await LocalCrypt().decrypt(stored), 'enc1:not really');
      expect(LocalCrypt.isEncrypted('enc1:not really'), isFalse);
    });

    test('a wrong key or tampering gives an unreadable marker, never a crash', () async {
      final stored = (await LocalCrypt().encrypt('secret'))!;

      LocalCrypt.useKeyForTesting(otherKey);
      expect(await LocalCrypt().decrypt(stored), '[unreadable message]');

      LocalCrypt.useKeyForTesting(key);
      final tampered = stored.substring(0, stored.length - 4) + 'AAAA';
      expect(await LocalCrypt().decrypt(tampered), '[unreadable message]');
    });

    test('with no key available, text is stored as it was (nothing is lost)', () async {
      LocalCrypt.useKeyForTesting(null);
      expect(await LocalCrypt().encrypt('hello'), 'hello');
    });
  });

  group('the real database', () {
    late AppDatabase db;
    setUp(() {
      LocalCrypt.useKeyForTesting(key);
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    Future<String?> rawText(String messageId) async {
      final row = await db
          .customSelect('SELECT plaintext FROM messages WHERE message_id = ?',
              variables: [Variable.withString(messageId)])
          .getSingle();
      return row.read<String?>('plaintext');
    }

    MessagesCompanion message(String id, String? text) => MessagesCompanion(
          conversationId: const Value('peer'),
          fromId: const Value('peer'),
          ciphertext: const Value('x'),
          plaintext: Value(text),
          sentAt: Value(DateTime.now().millisecondsSinceEpoch),
          messageId: Value(id),
        );

    test('saved text is encrypted on disk and readable through the app code', () async {
      await db.messagesDao.insertMessage(message('m1', 'the launch code is 4821'));

      final onDisk = await rawText('m1');
      expect(onDisk, isNot(contains('4821')));
      expect(LocalCrypt.isEncrypted(onDisk), isTrue);

      final read = await db.messagesDao.getMessages('peer');
      expect(read.single.plaintext, 'the launch code is 4821');
      expect((await db.messagesDao.getLastMessage('peer'))!.plaintext, 'the launch code is 4821');
      expect((await db.messagesDao.getByMessageId('m1'))!.plaintext, 'the launch code is 4821');
      expect((await db.messagesDao.watchMessages('peer').first).single.plaintext, 'the launch code is 4821');
    });

    test('old plain rows are readable at once, then encrypted in the background', () async {
      // A row written the way the app used to: straight into the table.
      await db.customStatement(
          "INSERT INTO messages (conversation_id, from_id, ciphertext, plaintext, sent_at, delivered, read, message_id, is_queued) "
          "VALUES ('peer','peer','x','an older message',1,0,0,'old1',0)");

      expect(await rawText('old1'), 'an older message'); // plain on disk
      expect((await db.messagesDao.getByMessageId('old1'))!.plaintext, 'an older message');

      expect(await db.messagesDao.encryptLegacyRows(), 1);
      expect(await rawText('old1'), isNot(contains('older')));
      expect((await db.messagesDao.getByMessageId('old1'))!.plaintext, 'an older message');

      // Running it again changes nothing.
      expect(await db.messagesDao.encryptLegacyRows(), 0);
    });

    test('updating text and messages without text both work', () async {
      await db.messagesDao.insertMessage(message('m2', null));
      expect(await rawText('m2'), isNull);

      await db.messagesDao.savePlaintext('m2', 'edited later');
      expect(await rawText('m2'), isNot(contains('edited')));
      expect((await db.messagesDao.getByMessageId('m2'))!.plaintext, 'edited later');
    });
  });
}
