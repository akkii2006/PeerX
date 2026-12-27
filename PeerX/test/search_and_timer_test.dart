import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/messages/disappearing.dart';
import 'package:peerx/core/messages/message_search.dart';
import 'package:peerx/core/diagnostics/error_log.dart';
import 'package:peerx/data/db/database.dart';

void main() {
  test('search finds words in encrypted messages and skips notes and files', () async {
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 7)));
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    Future<void> add(String id, String from, String text, int at) => db.messagesDao.insertMessage(MessagesCompanion(
          conversationId: const Value('peer'), fromId: Value(from), ciphertext: const Value(''), plaintext: Value(text),
          sentAt: Value(at), delivered: const Value(true), read: const Value(true), messageId: Value(id), isQueued: const Value(false)));
    await add('a', 'peer', 'Lunch at the Beach cafe?', 1000);
    await add('b', 'me', 'sure, beach it is', 2000);
    await add('c', 'peer', '\u000cevent', 3000);
    await add('d', 'peer', 'nothing here', 4000);
    final hits = await MessageSearch.search('BEACH', 'me', db: db);
    expect(hits.map((h) => h.messageId), ['b', 'a']); // newest first
    expect(hits.first.mine, true);
    expect(await MessageSearch.search('b', 'me', db: db), isEmpty); // too short
    await db.close();
  });

  test('timer choices and view-once names', () {
    expect(disappearLabel(86400), '24 hours');
    expect(disappearLabel(0), 'Off');
    expect(isOnceName('once_ab12.jpg'), true);
    expect(isOnceName('photo.jpg'), false);
  });

  test('the error log keeps text free of personal things', () {
    final c = ErrorLog.clean('failed for bob@example.com at https://x.y/z with abcdefghijklmnopqrstuvwxyz0123456789ABCDEF');
    expect(c.contains('bob@'), false);
    expect(c.contains('https'), false);
    expect(c.contains('abcdefghijklmnopqrstuvwxyz0123456789'), false);
  });
}
