// The Android update card against a small server: it answers at once, shows
// the download really moving, can be cancelled, and ends at Install.
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:peerx/core/update/app_update.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/chats/chats_tab.dart';

void main() {
  testWidgets('tap, watch it move, cancel, carry on, install', (t) async {
    HttpOverrides.global = null; // real connections to the little server below
    PackageInfo.setMockInitialValues(appName: 'PeerX', packageName: 'p', version: '1', buildNumber: '69', buildSignature: '');
    final apk = List.generate(400000, (i) => i % 251);
    final sum = sha256.convert(apk).toString();
    late HttpServer server;
    var slow = true;
    late Directory dir;
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('upd');
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((req) async {
        if (req.uri.path == '/app/latest') {
          req.response.write('{"build":70,"size":${apk.length},"sha256":"$sum","notes":"A new version"}');
          return req.response.close();
        }
        final from = int.tryParse(RegExp(r'bytes=(\d+)-').firstMatch(req.headers.value('range') ?? '')?.group(1) ?? '') ?? 0;
        req.response.statusCode = from > 0 ? 206 : 200;
        req.response.contentLength = apk.length - from;
        // Slowly, in pieces, so the bar can be seen moving.
        for (var i = from; i < apk.length; i += 20000) {
          try {
            req.response.add(apk.sublist(i, (i + 20000).clamp(0, apk.length)));
            await req.response.flush();
          } catch (_) {
            return;
          }
          if (slow) await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        await req.response.close();
      });
    });
    final u = AppUpdate.instance
      ..pretendAndroid = true
      ..dirForTests = dir;
    await t.runAsync(() => u.offer('http://127.0.0.1:${server.port}', 'token', force: true));
    expect(u.available?.build, 70);

    await t.pumpWidget(MaterialApp(theme: buildPxTheme(Brightness.light, const Color(0xFF0A84FF)), home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: UpdateCard()))));
    expect(find.text('Download and update'), findsOneWidget);

    Future<void> wait(int ms) async {
      for (var i = 0; i < ms ~/ 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
    }

    // One tap: something shows straight away.
    await t.tap(find.text('Download and update'));
    await t.pump();
    expect(find.text('Download and update'), findsNothing, reason: 'the tap is answered at once');
    expect(find.text('Cancel'), findsOneWidget);
    await wait(500);
    final early = u.got;
    expect(find.textContaining('%'), findsOneWidget);
    await wait(400);
    expect(u.got, greaterThan(early), reason: 'it really moves');

    // Cancel stops it there and then.
    await t.tap(find.text('Cancel'));
    await t.pump();
    expect(find.text('Download and update'), findsOneWidget);
    final kept = u.got;
    await wait(400);
    expect(u.stage, 'idle');

    // Again: it carries on from where it was, and says so.
    slow = false;
    await t.tap(find.text('Download and update'));
    await wait(300);
    expect(kept, greaterThan(0));
    expect(u.resumedFrom, kept, reason: 'it carries on from where it stopped');
    for (var i = 0; i < 40 && u.stage != 'ready'; i++) {
      await wait(100);
    }
    expect(u.stage, 'ready');
    expect(find.text('Install'), findsOneWidget);
    await t.runAsync(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
  });

  testWidgets('a dropped line carries on by itself; a background download is waited for', (t) async {
    HttpOverrides.global = null;
    PackageInfo.setMockInitialValues(appName: 'PeerX', packageName: 'p', version: '1', buildNumber: '69', buildSignature: '');
    final apk = List.generate(300000, (i) => (i * 7) % 251);
    final sum = sha256.convert(apk).toString();
    late HttpServer server;
    late Directory dir;
    var drops = 2, served = 0;
    await t.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('upd2');
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((req) async {
        if (req.uri.path == '/app/latest') {
          req.response.write('{"build":71,"size":${apk.length},"sha256":"$sum"}');
          return req.response.close();
        }
        served++;
        final from = int.tryParse(RegExp(r'bytes=(\d+)-').firstMatch(req.headers.value('range') ?? '')?.group(1) ?? '') ?? 0;
        req.response.statusCode = from > 0 ? 206 : 200;
        req.response.contentLength = apk.length - from;
        if (drops-- > 0) {
          // The line goes dead part way.
          final sock = await req.response.detachSocket();
          sock.add(apk.sublist(from, from + 50000));
          await sock.flush();
          sock.destroy();
          return;
        }
        req.response.add(apk.sublist(from));
        await req.response.close();
      });
    });
    final u = AppUpdate.instance
      ..pretendAndroid = true
      ..dirForTests = dir
      ..stage = 'idle'
      ..available = null;
    await t.runAsync(() => u.offer('http://127.0.0.1:${server.port}', 'token', force: true));
    Future<void> wait(int ms) async {
      for (var i = 0; i < ms ~/ 20; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 500)); // lets the retry waits pass
      }
    }

    await t.pumpWidget(MaterialApp(theme: buildPxTheme(Brightness.light, const Color(0xFF0A84FF)), home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: UpdateCard()))));
    await t.tap(find.text('Download and update'));
    for (var i = 0; i < 400 && u.stage != 'ready'; i++) {
      await wait(40);
    }
    expect(u.stage, 'ready', reason: 'it got there with no taps after two drops');
    expect(served, greaterThanOrEqualTo(3));

    // A newer build the background is already fetching: the card shows it and waits.
    final apk72 = File('${dir.path}/PeerX-72.apk');
    final part = File('${apk72.path}.part'), lock = File('${apk72.path}.lock');
    await t.runAsync(() async {
      await part.writeAsBytes(apk.sublist(0, 100000));
      await lock.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
    });
    final before = served;
    u
      ..stage = 'idle'
      ..available = Release(72, apk.length, sum, '', 0);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    u.notifyListeners();
    await t.pump();
    await t.tap(find.text('Download and update'));
    await wait(600);
    expect(u.stage, 'downloading');
    expect(u.got, 100000, reason: 'progress read from the background download');
    expect(served, before, reason: 'no second download');
    // The background finishes.
    await t.runAsync(() async {
      await part.writeAsBytes(apk);
      await part.rename(apk72.path);
      await lock.delete();
    });
    for (var i = 0; i < 50 && u.stage != 'ready'; i++) {
      await wait(40);
    }
    expect(u.stage, 'ready');
    expect(served, before);
    await t.runAsync(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
  });
}
