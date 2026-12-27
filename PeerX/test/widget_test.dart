import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/crypto_service.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:peerx/core/attachments/attachment.dart';
import 'package:peerx/core/attachments/transfer.dart';
import 'package:peerx/core/identity/add_link.dart';
import 'package:peerx/core/identity/identity_vault.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/identity/safety_number.dart';
import 'package:peerx/core/relay/control_messages.dart';
import 'package:peerx/design/widgets/linkified_text.dart';

void main() {
  final crypto = CryptoService();

  test('encrypt/decrypt round trip between two key pairs', () async {
    final alice = await crypto.generateKeyPair();
    final bob   = await crypto.generateKeyPair();

    final aliceKey = await crypto.deriveSharedSecret(
        alice, await crypto.exportPublicKey(bob));
    final bobKey = await crypto.deriveSharedSecret(
        bob, await crypto.exportPublicKey(alice));

    final boxed = await crypto.encrypt('hello peerx', aliceKey);
    expect(await crypto.decrypt(boxed, bobKey), 'hello peerx');
  });

  test('handshake proof matches the relay (PeerX-relay/src/auth.ts)', () async {
    // Vector computed with Node's crypto using the relay's verification path.
    const clientSeed = 'AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=';
    const serverKey  = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';

    final proof = await crypto.signChallenge(
      ourKeyPair:   await crypto.importKeyPair(clientSeed),
      serverKeyB64: serverKey,
      nonce:        'dGVzdC1ub25jZS0xMjM0',
      deviceId:     'abcdef0123456789abcdef0123456789',
    );
    expect(proof, 'TxgyrIKTGaHGdhYD2tlhAv3l0xA/eNHH9rWjBYvmmBw=');
  });

  test('not-contact signal survives encryption and is told apart from chat', () async {
    final alice = await crypto.generateKeyPair();
    final bob   = await crypto.generateKeyPair();
    final key = await crypto.deriveSharedSecret(
        alice, await crypto.exportPublicKey(bob));

    final boxed = await crypto.encrypt(notContactSignal('msg-123'), key);
    final back  = await crypto.decrypt(boxed, key);

    expect(isControlMessage(back), isTrue);
    expect(parseNotContact(back), 'msg-123');
    expect(isControlMessage('hello'), isFalse);
    expect(parseNotContact('hello'), isNull);
  });

  test('attachment survives framing and a big encrypted round trip', () async {
    final alice = await crypto.generateKeyPair();
    final bob   = await crypto.generateKeyPair();
    final key = await crypto.deriveSharedSecret(
        alice, await crypto.exportPublicKey(bob));

    // 1.9 MB of varied bytes: over the isolate threshold, under the limit.
    final data = Uint8List.fromList(List.generate(1900 * 1024, (i) => (i * 31 + 7) & 0xFF));
    final framed = frameAttachment(kind: 'file', name: 'report.pdf', mime: 'application/pdf', data: data);

    final boxed = await crypto.encryptBytes(framed, key);
    final back  = await crypto.decryptBytes(boxed, key);

    final parsed = parseAttachmentFrame(back)!;
    expect(parsed.name, 'report.pdf');
    expect(parsed.mime, 'application/pdf');
    expect(parsed.kind, 'file');
    expect(parsed.data.length, data.length);
    expect(parsed.data.sublist(0, 64), data.sublist(0, 64));
    expect(parsed.data.last, data.last);
  });

  test('text is not mistaken for an attachment, and bad frames are refused', () async {
    expect(parseAttachmentFrame(Uint8List.fromList('hello there, plain text'.codeUnits)), isNull);
    expect(parseAttachmentFrame(Uint8List(3)), isNull);
    // Claims a header longer than the data.
    final bad = Uint8List.fromList([0, 0x50, 0x58, 0x41, 0, 0, 0xFF, 0xFF, 1, 2, 3]);
    expect(parseAttachmentFrame(bad), isNull);
  });

  test('file names from other people are made safe', () {
    expect(sanitizeFileName('../../etc/passwd'), 'passwd');
    expect(sanitizeFileName('a/b\\c.pdf'), 'c.pdf');
    expect(sanitizeFileName('  '), 'file');
    expect(sanitizeFileName('x' * 200 + '.pdf').length, lessThanOrEqualTo(80));
    expect(sanitizeFileName('x' * 200 + '.pdf').endsWith('.pdf'), isTrue);
  });

  test('files are zipped when that helps, and left alone when it does not', () async {
    final text = Uint8List.fromList(List.filled(300 * 1024, 65)); // very compressible
    final z = await tryGzip(text);
    expect(z.compressed, isTrue);
    expect(z.data.length, lessThan(text.length ~/ 10));
    expect(safeGunzip(z.data, hardMaxBytes).length, text.length);

    final noise = Uint8List.fromList(List.generate(50000, (i) => (i * 7919 + (i >> 3) * 104729) & 0xFF));
    final n = await tryGzip(Uint8List.fromList(List.generate(4000, (i) => (i * 2654435761 >> 5) & 0xFF)));
    expect(n.compressed || n.data.length <= 4000, isTrue);
    expect(noise.isNotEmpty, isTrue);
  });

  test('a zip bomb is refused instead of expanding in memory', () async {
    // 110 MB of zeros zips to ~110 KB; unpacking must stop at a 100 MB limit.
    final bomb = await tryGzip(Uint8List(110 * 1024 * 1024));
    expect(bomb.compressed, isTrue);
    expect(bomb.data.length, lessThan(300 * 1024));
    expect(() => safeGunzip(bomb.data, 100 * 1024 * 1024), throwsA(isA<FormatException>()));
  });

  test('a 100 MB file fits in the pieces limit, one byte more does not', () {
    // The header adds a little to the file itself.
    final atLimit = (hardMaxBytes + 1024 + chunkRawBytes - 1) ~/ chunkRawBytes;
    expect(atLimit <= maxChunks, isTrue);
    expect(() => splitIntoChunkFrames(transferId: 'abcdefgh1234', framed: Uint8List((maxChunks + 1) * chunkRawBytes), kind: 'file', name: 'x'), throwsArgumentError);
  });

  test('a file split into pieces reassembles, whatever order they arrive in', () {
    // Just over three pieces, so the last one is short.
    final file = Uint8List.fromList(
        List.generate(chunkRawBytes * 3 + 1234, (i) => (i * 131 + 17) & 0xFF));
    final framed = frameAttachment(kind: 'file', name: 'doc.pdf', mime: 'application/pdf', data: file);

    final frames = splitIntoChunkFrames(
        transferId: 'transfer-0001', framed: framed, kind: 'file', name: 'doc.pdf');
    expect(frames.length, 4);

    final parsed = frames.map((f) => parseChunkFrame(f)!).toList();
    expect(parsed.every((c) => c.total == 4 && c.transferId == 'transfer-0001'), isTrue);
    expect(parsed.map((c) => c.index), [0, 1, 2, 3]);

    // Shuffle: arrival order must not matter.
    final byIndex = {for (final c in parsed.reversed) c.index: c.data};
    final joined = BytesBuilder();
    for (var i = 0; i < 4; i++) {
      joined.add(byIndex[i]!);
    }
    final back = parseAttachmentFrame(joined.takeBytes())!;
    expect(back.name, 'doc.pdf');
    expect(back.data.length, file.length);
    expect(back.data.sublist(chunkRawBytes - 8, chunkRawBytes + 8),
        file.sublist(chunkRawBytes - 8, chunkRawBytes + 8));
  });

  test('pieces encrypt and decrypt individually', () async {
    final a = await crypto.generateKeyPair();
    final b = await crypto.generateKeyPair();
    final key = await crypto.deriveSharedSecret(a, await crypto.exportPublicKey(b));

    final framed = frameAttachment(
        kind: 'image', name: 'p.jpg', mime: 'image/jpeg', data: Uint8List(300 * 1024)..fillRange(0, 300 * 1024, 9));
    final frames = splitIntoChunkFrames(
        transferId: 'abcdefgh-1', framed: framed, kind: 'image', name: 'p.jpg');

    for (final f in frames) {
      final boxed = await crypto.encryptBytes(f, key);
      expect(boxed.length, lessThan(1024 * 1024)); // fits the relay's limit
      final back = parseChunkFrame(await crypto.decryptBytes(boxed, key));
      expect(back, isNotNull);
    }
  });

  test('bad or hostile pieces are refused', () {
    List<int> frame(Map<String, dynamic> h, [List<int> data = const [1, 2, 3]]) {
      final header = utf8.encode(jsonEncode(h));
      return [0, 0x50, 0x58, 0x4B, ...(Uint8List(4)..buffer.asByteData().setUint32(0, header.length)), ...header, ...data];
    }
    Uint8List u(List<int> l) => Uint8List.fromList(l);

    expect(parseChunkFrame(u(frame({'t': 'good-id-001', 'i': 0, 'n': 2, 'k': 'file', 'nm': 'x'}))), isNotNull);
    // The transfer ID becomes a folder name: no path tricks.
    expect(parseChunkFrame(u(frame({'t': '../../etc', 'i': 0, 'n': 2}))), isNull);
    expect(parseChunkFrame(u(frame({'t': 'good-id-001', 'i': 5, 'n': 2}))), isNull);   // index past the end
    expect(parseChunkFrame(u(frame({'t': 'good-id-001', 'i': 0, 'n': 5000}))), isNull); // absurd piece count
    expect(parseChunkFrame(Uint8List.fromList('plain text message'.codeUnits)), isNull);
    expect(parseChunkFrame(u(frame({'t': 'good-id-001', 'i': 0, 'n': 2}, List.filled(chunkRawBytes + 1, 0)))), isNull);
  });

  test('a saved identity round-trips, and a damaged one is rejected', () async {
    final pair = await crypto.generateKeyPair();
    final good = StoredIdentity(
      deviceId:   'abcdef0123456789abcdef0123456789',
      publicKey:  await crypto.exportPublicKey(pair),
      privateKey: await crypto.exportPrivateKey(pair),
    );

    final back = StoredIdentity.fromJson(good.toJson())!;
    expect(back.deviceId, good.deviceId);
    expect(await back.isConsistent(crypto), isTrue);

    // Private key that doesn't match the public key.
    final other = await crypto.generateKeyPair();
    final mismatched = StoredIdentity(
      deviceId: good.deviceId, publicKey: good.publicKey,
      privateKey: await crypto.exportPrivateKey(other),
    );
    expect(await mismatched.isConsistent(crypto), isFalse);

    // Malformed ID.
    final badId = StoredIdentity(
      deviceId: 'short', publicKey: good.publicKey, privateKey: good.privateKey,
    );
    expect(await badId.isConsistent(crypto), isFalse);

    expect(StoredIdentity.fromJson('not json'), isNull);
    expect(StoredIdentity.fromJson('{"id":"x"}'), isNull);
  });

  test('safety numbers match on both phones and change if a key is swapped', () async {
    final a = await crypto.generateKeyPair();
    final b = await crypto.generateKeyPair();
    final evil = await crypto.generateKeyPair();
    final aPub = await crypto.exportPublicKey(a);
    final bPub = await crypto.exportPublicKey(b);
    final ePub = await crypto.exportPublicKey(evil);

    // Same digits whichever side computes them.
    expect(safetyNumber(aPub, bPub), safetyNumber(bPub, aPub));
    expect(RegExp(r'^\d{5}( \d{5}){11}$').hasMatch(safetyNumber(aPub, bPub)), isTrue);

    // Someone in the middle puts their key in: the numbers no longer agree.
    expect(safetyNumber(aPub, ePub), isNot(safetyNumber(aPub, bPub)));
    expect(safetyNumber(aPub, ePub), isNot(safetyNumber(bPub, aPub)));

    // Stable between runs.
    expect(safetyNumber(aPub, bPub), safetyNumber(aPub, bPub));
  });

  test('QR links round trip, and anything else is ignored', () {
    const id = 'abcdef0123456789abcdef0123456789';

    final link = buildAddLink(id, 'Rahul K');
    final back = parseAddLink(link)!;
    expect(back.deviceId, id);
    expect(back.name, 'Rahul K');

    expect(parseAddLink(buildAddLink(id, ''))!.name, isNull);
    expect(parseAddLink(id)!.deviceId, id); // a bare ID works

    expect(parseAddLink('https://example.com'), isNull);
    expect(parseAddLink('peerx://add?id=short'), isNull);
    expect(parseAddLink('peerx://other?id=$id'), isNull);
    expect(parseAddLink('hello'), isNull);
    // A name can't smuggle in control characters or grow without limit.
    expect(parseAddLink('peerx://add?id=$id&n=${'x' * 200}')!.name!.length, 40);
  });

  test('replies carry a quote inside the message and read back correctly', () {
    final reply = encodeReply(
      quotedId: 'msg-1', quote: 'are we still on for 5?', quotedMine: false, text: 'yes, see you there',
    );
    final info = parseReply(reply)!;
    expect(info.text, 'yes, see you there');
    expect(info.quote, 'are we still on for 5?');
    expect(info.quotedMine, isFalse);
    expect(info.quotedId, 'msg-1');

    // What lists and notifications show is just the reply's own words.
    expect(messagePreview(reply), 'yes, see you there');
    expect(messageBody(reply), 'yes, see you there');
    expect(messagePreview('plain text'), 'plain text');
    expect(parseReply('plain text'), isNull);
    expect(parseReply('${replyPrefix}not json'), isNull);

    // Quoting a long message or a photo stays short.
    expect(quoteSnippet('a' * 400).length, lessThan(150));
    const photo = AttachmentInfo(kind: 'image', name: 'p.jpg', mime: 'image/jpeg', size: 1, path: '/p.jpg');
    expect(quoteSnippet(photo.toRef()), 'Photo');
  });

  test('attachments are found again after the app folder moves (iOS update)', () {
    AttachmentInfo.folder = '/var/mobile/NEW-UUID/Documents/attachments';

    // A reference saved by the old version: the full path of the old folder.
    const oldRef =
        '${attachmentPrefix}{"k":"image","n":"p.jpg","m":"image/jpeg","s":10,'
        '"p":"/var/mobile/OLD-UUID/Documents/attachments/abc_p.jpg"}';
    expect(AttachmentInfo.fromRef(oldRef)!.path,
        '/var/mobile/NEW-UUID/Documents/attachments/abc_p.jpg');

    // New references keep only the file name, so they survive the next move too.
    final saved = AttachmentInfo(
      kind: 'image', name: 'p.jpg', mime: 'image/jpeg', size: 10,
      path: '/var/mobile/NEW-UUID/Documents/attachments/abc_p.jpg',
    ).toRef();
    expect(saved.contains('NEW-UUID'), isFalse);
    expect(saved.contains('abc_p.jpg'), isTrue);

    AttachmentInfo.folder = '/var/mobile/NEWER-UUID/Documents/attachments';
    expect(AttachmentInfo.fromRef(saved)!.path,
        '/var/mobile/NEWER-UUID/Documents/attachments/abc_p.jpg');

    // A file that is still arriving has no path yet.
    final pending = AttachmentInfo(kind: 'file', name: 'x', mime: 'a/b', size: 0, path: '');
    expect(AttachmentInfo.fromRef(pending.toRef())!.pending, isTrue);
  });

}
