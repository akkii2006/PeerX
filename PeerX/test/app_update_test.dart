import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/update/app_update.dart';

void main() {
  final bytes = List.generate(100000, (i) => i % 251);
  final release = Release(63, bytes.length, sha256.convert(bytes).toString(), '', 0);

  test('a release is read only when it makes sense', () {
    expect(Release.parse('{"build":63,"size":5,"sha256":"${release.sha256}","notes":"x"}')!.build, 63);
    for (final bad in ['', 'nope', '{"build":63}', '{"build":0,"size":5,"sha256":"${release.sha256}"}', '{"build":1,"size":5,"sha256":"zz"}']) {
      expect(Release.parse(bad), isNull, reason: bad);
    }
  });

  test('a download carries on after a drop, and only the right file passes', () async {
    final asked = <String?>[];
    final server = await HttpServer.bind('127.0.0.1', 0);
    var drop = true;
    server.listen((req) async {
      asked.add(req.headers.value('range'));
      if (req.headers.value('authorization') != 'Bearer t') {
        req.response.statusCode = 401;
        return req.response.close();
      }
      final from = int.tryParse(RegExp(r'bytes=(\d+)-').firstMatch(req.headers.value('range') ?? '')?.group(1) ?? '') ?? 0;
      req.response.statusCode = from > 0 ? 206 : 200;
      // The first time, the line goes dead part way.
      final end = drop ? 40000 : bytes.length;
      drop = false;
      req.response.add(bytes.sublist(from, end));
      await req.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('upd');
    final part = File('${dir.path}/a.part');
    final url = Uri.parse('http://127.0.0.1:${server.port}/app/apk');
    await expectLater(fetchResuming(url, 't', part, release.size, (_, __) {}), throwsA(isA<HttpException>()));
    expect(await part.length(), 40000);
    final seen = <int>[];
    await fetchResuming(url, 't', part, release.size, (got, _) => seen.add(got));
    expect(asked.last, 'bytes=40000-');
    expect(seen.first, 40000, reason: 'it says where it carries on from');
    expect(seen.last, release.size);
    expect(await apkMatches(part, release), true);
    await part.writeAsBytes([...bytes.sublist(0, bytes.length - 1), 9]);
    expect(await apkMatches(part, release), false);
    await expectLater(fetchResuming(url, 'wrong', File('${dir.path}/b.part'), release.size, (_, __) {}), throwsA(isA<HttpException>()));
    // Cancelling stops it, keeping what came.
    final c = File('${dir.path}/c.part');
    await expectLater(fetchResuming(url, 't', c, release.size, (_, __) {}, stop: () => true), throwsA(isA<HttpException>()));
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('a crawling connection is dropped and the next one carries on', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    var opened = 0;
    server.listen((req) async {
      opened++;
      final from = int.tryParse(RegExp(r'bytes=(\d+)-').firstMatch(req.headers.value('range') ?? '')?.group(1) ?? '') ?? 0;
      req.response.statusCode = from > 0 ? 206 : 200;
      req.response.contentLength = bytes.length - from;
      // The first door crawls; the next is quick.
      final slow = opened == 1;
      for (var i = from; i < bytes.length; i += 2000) {
        try {
          req.response.add(bytes.sublist(i, (i + 2000).clamp(0, bytes.length)));
          await req.response.flush();
        } catch (_) {
          return;
        }
        if (slow) await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await req.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('slow');
    final part = File('${dir.path}/a.part');
    final url = Uri.parse('http://127.0.0.1:${server.port}/app/apk');
    // 2 KB every 0.1 s is 20 KB/s: far under the line.
    await expectLater(fetchResuming(url, 't', part, release.size, (_, __) {}, slowBelow: 100000), throwsA(isA<HttpException>().having((e) => e.message, 'message', 'Slow')));
    final kept = await part.length();
    expect(kept, greaterThan(0));
    await fetchResuming(url, 't', part, release.size, (_, __) {}, slowBelow: 100000);
    expect(await apkMatches(part, release), true);
    expect(opened, 2);
    await server.close(force: true);
    await dir.delete(recursive: true);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
