// Build 97 on the phone: the authenticator (codes match the standards,
// Google import, backup file), Cloud records kept sealed on the phone,
// address pictures, unlimited addresses.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PictureRecorder;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/auth/auth_store.dart';
import 'package:peerx/core/auth/otp.dart';
import 'package:peerx/core/cloud/cloud_records.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/mail/mail_pic.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/watch/watch.dart';
import 'package:peerx/core/cloud/cloud_apps.dart';
import 'package:peerx/core/shield/shield.dart';
import 'package:peerx/core/web/web_login.dart';
import 'package:crypto/crypto.dart' as hash;
import 'package:shared_preferences/shared_preferences.dart';

List<int> pb(int field, Object v) {
  List<int> varint(int x) {
    final out = <int>[];
    do {
      var b = x & 0x7f;
      x >>= 7;
      if (x != 0) b |= 0x80;
      out.add(b);
    } while (x != 0);
    return out;
  }

  if (v is int) return [...varint(field << 3), ...varint(v)];
  final bytes = v is String ? utf8.encode(v) : v as List<int>;
  return [...varint(field << 3 | 2), ...varint(bytes.length), ...bytes];
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 3)));
  });

  group('authenticator codes', () {
    test('match RFC 6238 and RFC 4226', () {
      final s1 = utf8.encode('12345678901234567890');
      final s256 = utf8.encode('12345678901234567890123456789012');
      final s512 = utf8.encode('1234567890123456789012345678901234567890123456789012345678901234');
      expect(otpCode(s1, 59 ~/ 30, digits: 8), '94287082');
      expect(otpCode(s1, 1111111109 ~/ 30, digits: 8), '07081804');
      expect(otpCode(s1, 20000000000 ~/ 30, digits: 8), '65353130');
      expect(otpCode(s256, 59 ~/ 30, digits: 8, algo: 'SHA256'), '46119246');
      expect(otpCode(s512, 59 ~/ 30, digits: 8, algo: 'SHA512'), '90693936');
      expect(otpCode(s1, 0), '755224');
      expect(otpCode(s1, 1), '287082');
      expect(otpCode(s1, 9), '520489');
    });

    test('base32 both ways, and setup links read right', () {
      expect(base32Encode(utf8.encode('12345678901234567890')), 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ');
      expect(base32Decode('gezd gnbv-gy3t qojq gezd gnbv gy3t qojq'), utf8.encode('12345678901234567890'));
      expect(base32Decode('not*base32'), isNull);
      final a = parseOtpAuth('otpauth://totp/ACME%20Co:john.doe@email.com?secret=HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ&issuer=ACME%20Co&algorithm=SHA256&digits=8&period=60', 'x')!;
      expect(a.issuer, 'ACME Co');
      expect(a.label, 'john.doe@email.com');
      expect(a.algo, 'SHA256');
      expect(a.digits, 8);
      expect(a.period, 60);
      expect(parseOtpAuth('otpauth://hotp/X?secret=GEZDGNBV&counter=5', 'y')!.counter, 5);
      expect(parseOtpAuth('https://example.com', 'z'), isNull);
      expect(parseOtpAuth('otpauth://totp/X?secret=', 'z'), isNull);
    });

    test("Google Authenticator's transfer code imports every account", () {
      final one = [...pb(1, utf8.encode('12345678901234567890')), ...pb(2, 'Example:alice@google.com'), ...pb(3, 'Example'), ...pb(4, 1), ...pb(5, 1), ...pb(6, 2)];
      final two = [...pb(1, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), ...pb(2, 'bob'), ...pb(4, 2), ...pb(5, 2), ...pb(6, 1), ...pb(7, 3)];
      final payload = [...pb(1, one), ...pb(1, two), ...pb(2, 1), ...pb(3, 1)];
      var n = 0;
      final list = parseGoogleMigration('otpauth-migration://offline?data=${Uri.encodeQueryComponent(base64Encode(payload))}', () => 'id${n++}')!;
      expect(list.length, 2);
      expect(list[0].issuer, 'Example');
      expect(list[0].label, 'alice@google.com');
      expect(list[0].codeAt(59), otpCode(utf8.encode('12345678901234567890'), 1));
      expect(list[1].algo, 'SHA256');
      expect(list[1].digits, 8);
      expect(list[1].hotp, true);
      expect(list[1].counter, 3);
      expect(parseGoogleMigration('otpauth-migration://offline?data=%%%', () => 'x'), isNull);
    });
  });

  group('kept on the phone', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('rec97');
      CloudRecords.dir = () async => dir;
    });

    test('records survive a restart, sealed (nothing readable in the file)', () async {
      final r = CloudRecords('notes', cloud: false);
      await r.put({'id': 'n1aaaaaaaaaaa', 'text': 'my secret shopping list'});
      final again = CloudRecords('notes', cloud: false);
      await again.load();
      expect(again.items['n1aaaaaaaaaaa']!['text'], 'my secret shopping list');
      final raw = await File('${dir.path}/notes.bin').readAsBytes();
      expect(latin1.decode(raw, allowInvalid: true).contains('shopping'), false);
      await again.remove('n1aaaaaaaaaaa');
      expect(again.items, isEmpty);
    });

    test('a different key per kind, all from the Cloud key', () async {
      final seed = Uint8List.fromList(List.generate(32, (i) => i));
      final a = await CloudRecords.keyFor(seed, 'notes'), b = await CloudRecords.keyFor(seed, 'pw');
      expect(a, isNot(b));
      expect(a, isNot(seed));
      expect(await CloudRecords.keyFor(seed, 'notes'), a, reason: 'the same every time');
    });

    test('a backup file opens only with its password', () async {
      final s = AuthStore.instance;
      await s.records.load();
      await s.add([OtpAccount(id: AuthStore.newId(), issuer: 'GitHub', label: 'me', secret: Uint8List.fromList(utf8.encode('12345678901234567890')))]);
      final file = await s.backup('correct horse battery');
      expect(utf8.decode(file).contains('GitHub'), false);
      expect(await s.readBackup(file, 'wrong password'), isNull);
      final back = await s.readBackup(file, 'correct horse battery');
      expect(back!.single.issuer, 'GitHub');
      expect(back.single.codeAt(59), otpCode(utf8.encode('12345678901234567890'), 1));
      expect(await s.add(back), 0, reason: 'already there');
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('address pictures', () {
    testWidgets('gradients are the same for the same address and seed, different otherwise', (t) async {
      Future<List<int>> draw(String addr, int style, int seed) async {
        final rec = PictureRecorder();
        paintMailGrad(Canvas(rec), const Size(40, 40), addr, style, seed);
        final img = await rec.endRecording().toImage(40, 40);
        final b = await img.toByteData();
        return b!.buffer.asUint8List().toList();
      }

      await t.runAsync(() async {
        for (var s = 0; s < mailGradStyles.length; s++) {
          expect(await draw('akhil@peerx.win', s, 7), await draw('Akhil@PeerX.win', s, 7));
          expect(await draw('akhil@peerx.win', s, 7), isNot(await draw('akhil@peerx.win', s, 8)));
        }
      });
    });
  });

  group('watch together', () {
    test('YouTube links of every kind are recognised; other links are not', () {
      for (final l in ['https://www.youtube.com/watch?v=dQw4w9WgXcQ', 'https://youtu.be/dQw4w9WgXcQ?si=abc', 'https://m.youtube.com/watch?feature=share&v=dQw4w9WgXcQ', 'https://youtube.com/shorts/dQw4w9WgXcQ', 'https://www.youtube.com/live/dQw4w9WgXcQ', 'https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=x', 'check this https://youtu.be/dQw4w9WgXcQ !']) {
        expect(youTubeId(l), 'dQw4w9WgXcQ', reason: l);
      }
      expect(youTubeId('https://vimeo.com/123'), isNull);
      expect(youTubeId('https://youtube.com/channel/UC123'), isNull);
    });

    test('the card round-trips and shows text to older apps', () {
      final c = WatchCard('dQw4w9WgXcQ', 'Never Gonna Give You Up');
      final t = c.encode();
      expect(WatchCard.parse(t)!.title, 'Never Gonna Give You Up');
      expect(t, contains('youtu.be/dQw4w9WgXcQ'));
      expect(WatchCard.parse('hello'), isNull);
      expect(WatchCard.parse('${watchPrefix}{"v":"bad"}'), isNull);
    });

    test('everyone works out the same position from the shared state', () {
      final st = WatchState(video: 'dQw4w9WgXcQ', title: 't', playing: true, pos: 10, at: 1000000, host: 'h');
      expect(st.posAt(1005000), closeTo(15, 1e-9));
      expect(st.copy(playing: false).posAt(1005000), 10);
      final back = WatchState.fromJson(st.toJson())!;
      expect(back.posAt(1003000), closeTo(13, 1e-9));
    });

    test('the newest change wins; only the host controls when they say so', () {
      final hub = WatchHub.instance;
      final s = WatchSession('chat', 'card', const WatchState(video: 'dQw4w9WgXcQ', title: 't', playing: false, pos: 0, at: 0, host: 'host', rev: 1, by: 'host'));
      Map<String, dynamic> st(WatchState x) => {'a': 'st', 's': x.toJson()};
      hub.apply(s, 'friend', st(s.state.copy(playing: true, rev: 2, by: 'friend')));
      expect(s.state.playing, true);
      hub.apply(s, 'other', st(s.state.copy(playing: false, rev: 1, by: 'other')));
      expect(s.state.playing, true, reason: 'older change ignored');
      hub.apply(s, 'host', st(s.state.copy(hostOnly: true, rev: 3, by: 'host')));
      hub.apply(s, 'friend', st(s.state.copy(playing: false, rev: 4, by: 'friend')));
      expect(s.state.playing, true, reason: 'only the host now');
      hub.apply(s, 'friend', st(s.state.copy(host: 'friend', hostOnly: false, rev: 9, by: 'friend')));
      expect(s.state.host, 'host', reason: 'nobody else takes over the host');
      hub.apply(s, 'host', st(s.state.copy(playing: false, rev: 5, by: 'host')));
      expect(s.state.playing, false);
      hub.apply(s, 'friend', {'a': 'wait'});
      expect(s.waiting, {'friend'});
      hub.apply(s, 'friend', {'a': 'ready'});
      expect(s.waiting, isEmpty);
      hub.apply(s, 'friend', {'a': 'join'});
      expect(s.watching, contains('friend'));
      hub.apply(s, 'friend', {'a': 'leave'});
      expect(s.watching, isNot(contains('friend')));
    });

    test('reactions reach the screen; nonsense is dropped', () async {
      final s = WatchSession('chat', 'card2', const WatchState(video: 'dQw4w9WgXcQ', title: 't', playing: false, pos: 0, at: 0, host: 'h'));
      final got = <String>[];
      final sub = s.reactions.stream.listen((r) => got.add(r.$2));
      WatchHub.instance.apply(s, 'a', {'a': 'rx', 'e': '🔥'});
      WatchHub.instance.apply(s, 'a', {'a': 'rx', 'e': 'a very long text not an emoji'});
      await Future<void>.delayed(Duration.zero);
      expect(got, ['🔥']);
      await sub.cancel();
    });
  });

  group('calendar', () {
    CalEvent ev(Map<String, dynamic> j) => CalEvent({'id': 'e1', 't': 'ev', ...j});
    test('one-off, daily, weekly, monthly (on the 31st), yearly, and until', () {
      final day = DateTime(2027, 1, 31, 9);
      final once = ev({'start': day.millisecondsSinceEpoch, 'end': day.add(const Duration(hours: 1)).millisecondsSinceEpoch});
      expect(once.occurrences(DateTime(2027, 1, 31), DateTime(2027, 2, 1)), [day]);
      expect(once.occurrences(DateTime(2027, 2, 1), DateTime(2027, 2, 2)), isEmpty);
      final monthly = ev({'start': day.millisecondsSinceEpoch, 'end': day.millisecondsSinceEpoch, 'rep': 'monthly'});
      expect(monthly.occurrences(DateTime(2027, 2, 1), DateTime(2027, 3, 1)).single, DateTime(2027, 2, 28, 9), reason: 'the last day when a month is shorter');
      expect(monthly.occurrences(DateTime(2027, 3, 1), DateTime(2027, 4, 1)).single, DateTime(2027, 3, 31, 9), reason: 'back to the 31st after');
      final daily = ev({'start': DateTime(2000, 1, 1, 8).millisecondsSinceEpoch, 'end': DateTime(2000, 1, 1, 8, 30).millisecondsSinceEpoch, 'rep': 'daily'});
      expect(daily.occurrences(DateTime(2027, 5, 5), DateTime(2027, 5, 6)).single, DateTime(2027, 5, 5, 8), reason: 'a daily event from long ago still shows');
      final weekly = ev({'start': DateTime(2027, 1, 4, 10).millisecondsSinceEpoch, 'end': DateTime(2027, 1, 4, 11).millisecondsSinceEpoch, 'rep': 'weekly', 'until': DateTime(2027, 1, 20).millisecondsSinceEpoch});
      expect(weekly.occurrences(DateTime(2027, 1, 1), DateTime(2027, 2, 1)).length, 3);
      final bday = ev({'start': DateTime(1990, 6, 15).millisecondsSinceEpoch, 'end': DateTime(1990, 6, 16).millisecondsSinceEpoch, 'all': true, 'rep': 'yearly'});
      expect(bday.occurrences(DateTime(2027, 6, 15), DateTime(2027, 6, 16)).single, DateTime(2027, 6, 15));
      expect(bday.occurrences(DateTime(2027, 6, 16), DateTime(2027, 6, 17)), isEmpty, reason: 'an all-day event is only its own day');
    });
  });

  group('passwords', () {
    test('CSV exports from Chrome and 1Password are read, quotes and commas included', () {
      final chrome = parsePasswordCsv('name,url,username,password,note\r\nGitHub,https://github.com,me@x.com,"p,a""ss",\r\nEmpty,https://x.com,u,,\r\n');
      expect(chrome.length, 1);
      expect(chrome.single['pass'], 'p,a"ss');
      expect(chrome.single['user'], 'me@x.com');
      final op = parsePasswordCsv('Title,Website,Username,Password,Notes\nBank,bank.com,alice,s3cr3t!,"line1\nline2"\n');
      expect(op.single['notes'], 'line1\nline2');
      expect(parsePasswordCsv('just,some,columns\na,b,c'), isEmpty);
    });

    test('weak and reused found; made passwords are strong', () {
      expect(PasswordCheck.weak('password123'), true);
      expect(PasswordCheck.weak('short'), true);
      expect(PasswordCheck.weak('alllowercaseletters'), true);
      expect(PasswordCheck.weak('Tr0ub4dor&3xyz'), false);
      final r = PasswordCheck.reused([Login({'id': 'a', 'pass': 'same'}), Login({'id': 'b', 'pass': 'same'}), Login({'id': 'c', 'pass': 'other'})]);
      expect(r, {'same'});
      final g = {for (var i = 0; i < 50; i++) PasswordCheck.generate()};
      expect(g.length, 50);
      for (final p in g) {
        expect(p.length, 20);
        expect(PasswordCheck.weak(p), false);
      }
      expect(Login({'id': 'x', 'url': 'https://www.github.com/login'}).title, 'github.com');
    });
  });

  group('signing in on a computer with a code', () {
    String b32(List<int> d) {
      const a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
      final sb = StringBuffer();
      var buf = 0, bits = 0;
      for (final x in d) {
        buf = (buf << 8) | x;
        bits += 8;
        while (bits >= 5) {
          bits -= 5;
          sb.write(a[(buf >> bits) & 31]);
        }
        buf &= (1 << bits) - 1;
      }
      if (bits > 0) sb.write(a[(buf << (5 - bits)) & 31]);
      return sb.toString();
    }

    test("the code's fingerprint must match the browser's key", () async {
      final pid = List.generate(16, (i) => i + 1);
      final pub = List.generate(32, (i) => 200 - i);
      final fp = hash.sha256.convert(pub).bytes.sublist(0, 10);
      final code = 'PX-M${b32([...pid, ...fp])}'.replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]}-');
      final pidB64 = base64Url.encode(pid).replaceAll('=', '');
      final link = await webLinkFromCode(code, (p) async {
        expect(p, pidB64);
        return {'pub': base64Url.encode(pub)};
      });
      expect(link!.mail, true);
      expect(link.pid, pidB64);
      expect(link.pub, pub);
      // A swapped key (someone in the middle) is refused.
      final other = [...pub]..[0] ^= 1;
      expect(() => webLinkFromCode(code, (_) async => {'pub': base64Url.encode(other)}), throwsA(isA<FormatException>()));
      expect(await webLinkFromCode('hello', (_) async => {}), isNull);
    });
  });

  test("Shield's pass hash is the same as the Pi's", () {
    final h = Shield.passHash('20261228', List.generate(32, (i) => i), 256);
    String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    expect(hex(h.sublist(0, 32)), '222e220e2f3f89fc8e5aab4fc7acf864d697a1a27136f97e9def83de730b32bd');
    expect(hex(h.sublist(h.length - 8)), '597848d16c23cb0d');
  });
}
