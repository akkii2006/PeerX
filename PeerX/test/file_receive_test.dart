import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:peerx/core/attachments/attachment.dart';
import 'package:peerx/core/attachments/transfer.dart';
import 'package:peerx/core/crypto/crypto_service.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/relay/relay_service.dart';
import 'package:peerx/data/db/database.dart';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

// A photo sent the way phones send it (in pieces, each a big encrypted
// message) goes through the same entry point a live connection uses, and
// ends up in the chat. Build 78 dropped every piece here.
void main() {
  test('a photo in pieces arrives in the chat', () async {
    final tmp = Directory.systemTemp.createTempSync('files');
    PathProviderPlatform.instance = _Paths(tmp.path);
    AttachmentInfo.folder = '${tmp.path}/attachments';
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 5)));
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);

    final c = CryptoService();
    final mine = await c.generateKeyPair(), theirs = await c.generateKeyPair();
    final myPub = await c.exportPublicKey(mine), theirPub = await c.exportPublicKey(theirs);
    const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', alice = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    IdentityService().useForTesting(deviceId: me, publicKey: myPub, keyPair: mine);
    await db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: alice, publicKey: theirPub, createdAt: 1, nickname: const Value('Alice')));

    // About 700 KB of photo: three pieces, each well over 64 KB on the wire.
    final r = Random(1);
    final photo = Uint8List.fromList(List.generate(700 * 1024, (_) => r.nextInt(256)));
    final framed = frameAttachment(kind: 'image', name: 'beach.jpg', mime: 'image/jpeg', data: photo);
    final frames = splitIntoChunkFrames(transferId: 'transfer-0001', framed: framed, kind: 'image', name: 'beach.jpg');
    expect(frames.length, greaterThan(1));
    final key = await c.deriveSharedSecret(theirs, myPub);
    var n = 0;
    for (final f in frames) {
      final raw = jsonEncode({
        'type': 'message', 'from': alice, 'to': me, 'messageId': 'piece-${n++}',
        'sentAt': DateTime.now().millisecondsSinceEpoch, 'payload': await c.encryptBytes(f, key),
      });
      expect(raw.length, greaterThan(64 * 1024));
      RelayService().debugOnData(raw);
    }

    Message? got;
    for (var i = 0; i < 100 && got == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      got = await db.messagesDao.getByMessageId('transfer-0001');
      if (!(got?.plaintext ?? '').startsWith(attachmentPrefix)) got = null;
      final info = AttachmentInfo.fromRef(got?.plaintext);
      if (info == null || info.path.isEmpty) got = null;
    }
    expect(got, isNotNull, reason: 'the photo never arrived');
    final info = AttachmentInfo.fromRef(got!.plaintext)!;
    expect(info.kind, 'image');
    expect(File(info.path).readAsBytesSync(), photo);
    // One chat row for the photo, not one per piece.
    final rows = await db.select(db.messages).get();
    expect(rows.where((m) => m.conversationId == alice).length, 1);
    await db.close();
    tmp.deleteSync(recursive: true);
  });
}
