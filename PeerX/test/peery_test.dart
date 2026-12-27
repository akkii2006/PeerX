import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/peery/peery_codec.dart';
import 'package:peerx/peery/peery_pack.dart';

Uint8List _bytes(int n, [int seed = 1]) {
  final r = Random(seed);
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

PeerYHeader _head(Uint8List data, {int block = 600, int flags = 0, Uint8List? salt, Uint8List? check}) => PeerYHeader(
      session: 0xA1B2C3D4, flags: flags, kind: 1, block: block, length: data.length, sha: Uint8List.fromList(sha256.convert(data).bytes), name: 'IMG_0001.jpg', salt: salt, check: check,
    );

/// Sends [data] through the whole chain (codes as text) with [drop] deciding
/// which codes are lost, and returns what the receiver rebuilt.
Uint8List? _run(Directory dir, Uint8List data, {bool Function(int i)? drop, bool shuffle = false, int block = 600, Uint8List? key, int maxCodes = 100000}) {
  final src = File('${dir.path}/src.bin')..writeAsBytesSync(data);
  var h = _head(data, block: block, flags: key == null ? 0 : peeryEncrypted, salt: key == null ? null : Uint8List(8), check: key == null ? null : peeryCheck(key));
  final enc = PeerYEncoder(h, src, key: key);
  final parsed = peeryParse(enc.headerText)!.header!;
  final dec = PeerYDecoder(parsed, File('${dir.path}/got.bin'));
  final texts = <String>[];
  var i = 0;
  while (!dec.done && i < maxCodes) {
    texts.add(enc.nextText());
    final t = texts.last;
    if (shuffle && texts.length % 50 == 0) {
      texts.shuffle(Random(7));
      for (final x in texts) {
        final p = peeryParse(x)!;
        dec.add(p.data!);
      }
      texts.clear();
    } else if (!shuffle) {
      if (drop == null || !drop(i)) dec.add(peeryParse(t)!.data!);
    }
    i++;
  }
  if (shuffle) {
    for (final x in texts) {
      dec.add(peeryParse(x)!.data!);
    }
  }
  enc.close();
  if (!dec.done) {
    dec.abandon();
    return null;
  }
  dec.finish();
  return File('${dir.path}/got.bin').readAsBytesSync();
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('peery'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('base45 round trips every length and rejects junk', () {
    for (var n = 0; n < 40; n++) {
      final d = _bytes(n, n + 3);
      expect(base45Decode(base45Encode(d)), d, reason: '$n');
    }
    expect(base45Decode('ab'), isNull);
    expect(base45Decode('GGW'), isNull); // over 65535
    // Only characters a QR can hold in its dense mode.
    expect(RegExp(r'^[0-9A-Z $%*+\-./:]*$').hasMatch(base45Encode(_bytes(500))), true);
  });

  test('the header survives, and a damaged one is refused', () {
    final data = _bytes(1000);
    final h = _head(data);
    final back = PeerYHeader.decode(h.encode())!;
    expect(back.name, 'IMG_0001.jpg');
    expect(back.length, 1000);
    expect(back.block, 600);
    expect(back.sha, h.sha);
    expect(back.session, 0xA1B2C3D4);
    final bad = h.encode()..[20] ^= 1;
    expect(PeerYHeader.decode(bad), isNull);
    // With a passcode the salt and check come through.
    final e = PeerYHeader.decode(_head(data, flags: peeryEncrypted, salt: Uint8List.fromList(List.filled(8, 9)), check: Uint8List.fromList([1, 2, 3, 4])).encode())!;
    expect(e.encrypted, true);
    expect(e.salt, List.filled(8, 9));
    expect(e.check, [1, 2, 3, 4]);
    // A big length (over 4 GB) is kept whole.
    final big = PeerYHeader(session: 1, flags: 0, kind: 0, block: 600, length: 5000000000, sha: Uint8List(32), name: 'x');
    expect(PeerYHeader.decode(big.encode())!.length, 5000000000);
  });

  test('a data code with a flipped bit is refused', () {
    final d = PeerYData.encode(1, 2, 3, _bytes(600));
    expect(PeerYData.decode(d)!.group, 2);
    d[100] ^= 4;
    expect(PeerYData.decode(d), isNull);
  });

  test('a file arrives when nothing is lost', () {
    for (final n in [1, 599, 600, 601, 48 * 600, 48 * 600 + 1, 100000]) {
      final data = _bytes(n, n);
      expect(_run(dir, data), data, reason: '$n bytes');
    }
  });

  test('a file arrives when many codes are lost', () {
    final data = _bytes(300000, 5);
    final r = Random(11);
    // Lose one code in five, at random.
    expect(_run(dir, data, drop: (_) => r.nextInt(5) == 0), data);
    // Lose a long run in the middle (a hand that shook).
    expect(_run(dir, data, drop: (i) => i > 100 && i < 220), data);
    // Lose every other code.
    expect(_run(dir, data, drop: (i) => i.isEven), data);
  });

  test('codes in any order, repeated, still add up', () {
    final data = _bytes(200000, 9);
    expect(_run(dir, data, shuffle: true), data);
  });

  test('joining late (the first codes missed) still works', () {
    final data = _bytes(150000, 4);
    expect(_run(dir, data, drop: (i) => i < 120), data);
  });

  test('the decoder never needs much more than the file itself', () {
    final data = _bytes(400000, 2);
    final src = File('${dir.path}/s.bin')..writeAsBytesSync(data);
    final enc = PeerYEncoder(_head(data), src);
    final dec = PeerYDecoder(PeerYHeader.decode(_head(data).encode())!, File('${dir.path}/g.bin'));
    final r = Random(3);
    var used = 0;
    while (!dec.done && used < 5000) {
      final p = peeryParse(enc.nextText())!.data!;
      used++;
      if (r.nextInt(10) == 0) continue; // a tenth lost
      dec.add(p);
    }
    expect(dec.done, true);
    // 10% lost: about 11% extra codes are enough, with slack for the groups' spread.
    expect(used, lessThan((data.length / 600 * 1.35).ceil()));
    enc.close();
    dec.abandon();
  });

  test('another session\'s codes are ignored', () {
    final a = _bytes(5000, 1);
    final src = File('${dir.path}/s.bin')..writeAsBytesSync(a);
    final other = PeerYHeader(session: 99, flags: 0, kind: 0, block: 600, length: 5000, sha: Uint8List(32), name: 'o');
    final enc = PeerYEncoder(other, src);
    final dec = PeerYDecoder(_head(a), File('${dir.path}/g.bin'));
    expect(dec.add(peeryParse(enc.nextText())!.data!), false);
    expect(dec.known, 0);
    enc.close();
    dec.abandon();
  });

  test('a passcode keeps the file scrambled in the air and restores it', () {
    final data = _bytes(80000, 6);
    final salt = Uint8List(8);
    final key = peeryKey('open sesame', salt, rounds: 50);
    final got = _run(dir, data, key: key)!;
    expect(got, isNot(data)); // what the receiver holds is still scrambled
    final h = PeerYHeader(session: 0xA1B2C3D4, flags: peeryEncrypted, kind: 1, block: 600, length: data.length, sha: Uint8List(32), name: 'x', salt: salt, check: peeryCheck(key));
    peeryUnscramble('${dir.path}/got.bin', '${dir.path}/plain.bin', h, key);
    expect(File('${dir.path}/plain.bin').readAsBytesSync(), data);
    // A wrong passcode makes a different check, and different bytes.
    final wrong = peeryKey('open sesame!', salt, rounds: 50);
    expect(peeryCheck(wrong), isNot(peeryCheck(key)));
    peeryUnscramble('${dir.path}/got.bin', '${dir.path}/bad.bin', h, wrong);
    expect(File('${dir.path}/bad.bin').readAsBytesSync(), isNot(data));
  });

  test('several files travel as one bundle and come apart safely', () async {
    final a = File('${dir.path}/a.txt')..writeAsStringSync('hello');
    final b = File('${dir.path}/b.bin')..writeAsBytesSync(_bytes(70000, 8));
    final bundle = File('${dir.path}/pkg.pyb');
    await peeryWriteBundle([(name: 'a.txt', file: a), (name: '../../evil.sh', file: b), (name: 'a.txt', file: a)], bundle);
    final out = Directory('${dir.path}/out')..createSync();
    final files = peeryReadBundle(bundle, out);
    expect(files.length, 3);
    for (final f in files) {
      expect(f.parent.path, out.path); // nothing escapes the folder
    }
    expect(files[0].readAsStringSync(), 'hello');
    expect(files[1].readAsBytesSync(), b.readAsBytesSync());
    expect(files[2].path, isNot(files[0].path)); // a clash got its own name
    expect(files[2].readAsStringSync(), 'hello');
  });

  test('never gets stuck: many runs with heavy random loss all finish', () {
    // 82 blocks: the size that got stuck at 78/82 before.
    final data = _bytes(82 * 600 - 100, 21);
    for (var seed = 0; seed < 300; seed++) {
      final r = Random(seed);
      final loss = [0.2, 0.4, 0.6][seed % 3];
      final got = _run(dir, data, drop: (_) => r.nextDouble() < loss, maxCodes: 3000);
      expect(got, data, reason: 'seed $seed loss $loss');
    }
  });

  test('a big file with heavy loss finishes too', () {
    final data = _bytes(600 * 48 * 12 + 77, 33);
    final r = Random(5);
    expect(_run(dir, data, drop: (_) => r.nextDouble() < 0.45, maxCodes: 20000), data);
  });

  test('the receiver can tell when codes go by too fast', () {
    final data = _bytes(60000, 2);
    final src = File('${dir.path}/s.bin')..writeAsBytesSync(data);
    final h = _head(data);
    final enc = PeerYEncoder(h, src);
    final dec = PeerYDecoder(h, File('${dir.path}/g.bin'));
    for (var i = 0; i < 80; i++) {
      final p = peeryParse(enc.nextText())!.data!;
      if (i % 3 != 0) continue; // two of every three missed
      dec.add(p);
    }
    expect(dec.missRate, greaterThan(0.4));
    enc.close();
    dec.abandon();
  });

  test('long names are cut in the middle, keeping the extension', () {
    final n = peeryShortName('image_picker_6F8C2D2A-1F3E-4B62-9D7A-AB12CD34EF56-12345-0000012345ABCDEF1234567890ABCDEF.jpg', 60);
    expect(n.length, 60);
    expect(n.endsWith('.jpg'), true);
    expect(peeryShortName('short.png', 60), 'short.png');
    final h = PeerYHeader(session: 1, flags: 0, kind: 1, block: 600, length: 10, sha: Uint8List(32), name: 'x' * 200 + '.heic');
    expect(PeerYHeader.decode(h.encode())!.name.endsWith('.heic'), true);
  });

  test('a file that lost its name still shows what it is', () {
    expect(peerySniff([0xFF, 0xD8, 0xFF, 0xE0, 0, 0]), 'jpg');
    expect(peerySniff([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]), 'png');
    expect(peerySniff([0, 0, 0, 0x18, ...'ftypheic'.codeUnits]), 'heic');
    expect(peerySniff([0, 0, 0, 0x18, ...'ftypqt  '.codeUnits]), 'mov');
    expect(peerySniff([0, 0, 0, 0x18, ...'ftypisom'.codeUnits]), 'mp4');
    expect(peerySniff([...'%PDF-1.7'.codeUnits]), 'pdf');
    expect(peerySniff([0x50, 0x4B, 0x03, 0x04]), 'zip');
    expect(peerySniff([1, 2, 3]), isNull);
  });
}
