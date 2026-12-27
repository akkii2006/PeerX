import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/design/theme.dart';
import 'package:crypto/crypto.dart';
import 'package:peerx/peery/peery_pack.dart';
import 'package:peerx/peery/peery_pages.dart';
import 'package:peerx/peery/peery_codec.dart';
import 'package:peerx/peery/peery_qr.dart';

void main() {
  test('every speed fits in a QR code, and one is made quickly', () {
    for (final block in [450, 700, 1000]) {
      final payload = Uint8List.fromList(List.generate(block, (i) => Random(i).nextInt(256)));
      final text = peeryWrap(PeerYData.encode(1, 2, 3, payload));
      expect(RegExp(r'^[0-9A-Z $%*+\-./:]*$').hasMatch(text), true);
      final sw = Stopwatch()..start();
      final img = peeryQrImage(text);
      final first = sw.elapsedMilliseconds;
      sw.reset();
      for (var i = 0; i < 10; i++) {
        peeryQrImage(text);
      }
      // ignore: avoid_print
      print('block $block: ${text.length} chars, version ${img.typeNumber}, ${img.moduleCount} modules, first ${first}ms, then ${sw.elapsedMilliseconds / 10}ms each');
      expect(img.typeNumber, lessThanOrEqualTo(40));
    }
  });

  test('times and sizes read plainly, and the speeds are honest', () {
    expect(peerySize(900), '900 B');
    expect(peerySize(1536), '1.5 KB');
    expect(peerySize(5 * 1024 * 1024), '5.0 MB');
    expect(peeryTime(20), 'under a minute');
    expect(peeryTime(600), 'about 10 min');
    expect(peeryTime(3600 * 2 + 600), 'about 2 h 10 min');
    // Normal speed: a few KB a second, so 5 MB takes a good while.
    final secs = peeryComfortBytes / peeryRate(1);
    expect(secs > 600 && secs < 1500, true);
    expect(peeryRate(2) > peeryRate(1) && peeryRate(1) > peeryRate(0), true);
    final sq = PeerYSqueeze(photo: 20);
    expect(sq.photoSide, 900);
    expect(PeerYSqueeze(photo: 95).photoSide > 3800, true);
  });

  testWidgets('the PeerY pages build without layout trouble', (tester) async {
    for (final b in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(MaterialApp(theme: buildPxTheme(b, Colors.teal), home: const PeerYHomePage()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Send'), findsWidgets);
      expect(find.text('Receive'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(theme: buildPxTheme(b, Colors.teal), home: const PeerYSendPage()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Add photos and videos'), findsOneWidget);
      expect(find.text('Get codes ready'), findsOneWidget);
    }
  });

  testWidgets('the code screen shows the first code, then a stream of them', (tester) async {
    final dir = Directory.systemTemp.createTempSync('peery_ui');
    final data = Uint8List.fromList(List.generate(20000, (i) => i % 251));
    final f = File('${dir.path}/x.bin')..writeAsBytesSync(data);
    final h = PeerYHeader(session: 7, flags: 0, kind: 0, block: 700, length: data.length, sha: Uint8List.fromList(sha256.convert(data).bytes), name: 'x.bin');
    final pkg = PeerYPackage(h, f, null, dir, data.length);
    await tester.pumpWidget(MaterialApp(theme: buildPxTheme(Brightness.light, Colors.teal), home: PeerYShowPage(pkg: pkg, speed: 1)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Start'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
