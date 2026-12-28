// PeerX Mail from end to end: the real relay (needs `npm run build` in
// PeerX-relay; skipped without it) and the real phone code. Outgoing mail to
// the internet lands in a folder instead (MAIL_TEST_SINK).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:peerx/core/cloud/cloud_api.dart';
import 'package:peerx/core/cloud/cloud_keys.dart';
import 'package:peerx/core/cloud/cloud_store.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/mail/mail_box.dart';
import 'package:peerx/core/mail/mail_crypto.dart';
import 'package:peerx/core/mail/mail_notify.dart';
import 'package:peerx/core/mail/mail_service.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/web/web_login.dart';
import 'package:peerx/core/cloud/cloud_records.dart';
import 'package:peerx/core/shield/shield.dart';
import 'package:shared_preferences/shared_preferences.dart';

final relayDir = Platform.environment['PEERX_RELAY'] ?? '${Platform.environment['HOME']}/Desktop/PeerX/PeerX-relay';

void main() {
  final built = File('$relayDir/dist/mail.js').existsSync();
  late Directory tmp;
  late Process relay;
  late String base;
  final log = <String>[];
  String? seed;
  final store = CloudStore.instance;
  final mail = MailService.instance;
  Map<String, dynamic>? shared;
  final topics = <String, bool>{};

  setUpAll(() async {
    if (!built) return;
    tmp = await Directory.systemTemp.createTemp('mail_e2e');
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close();
    await Directory('${tmp.path}/drive').create();
    relay = await Process.start('node', ['$relayDir/dist/server.js'], environment: {
      'PORT': '$port',
      'STATE_FILE': '${tmp.path}/relay/state.json',
      'PZ_MIN_FREE_MB': '1',
      'CLOUD_ROOT': '${tmp.path}/drive',
      'CLOUD_REQUIRE_MOUNT': '0',
      'CLOUD_CAPACITY_MB': '8192',
      'MAIL_TEST_SINK': '${tmp.path}/sink',
      'SHIELD_TEST_LISTS': 'ads.example.com,tracker.net',
    });
    relay.stdout.transform(const SystemEncoding().decoder).listen(log.add);
    relay.stderr.transform(const SystemEncoding().decoder).listen(log.add);
    base = 'http://127.0.0.1:$port';
    for (var i = 0; i < 80; i++) {
      try {
        final r = await http.get(Uri.parse('$base/health'));
        if (r.statusCode == 200) break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 5)));
    CloudStore.baseUrl = () => base;
    CloudStore.outboxDir = () async => Directory('${tmp.path}/outbox');
    CloudStore.cacheDir = () async => Directory('${tmp.path}/cache');
    CloudStore.loadSeed = () async => seed;
    CloudStore.saveSeed = (s) async => seed = s;
    store.resetForTests();
    store.useApi(CloudApi(base));
    MailService.baseDir = () async => Directory('${tmp.path}/mailbox');
    MailService.tempDir = () async => Directory('${tmp.path}/tmpfiles')..createSync(recursive: true);
    MailService.sharePush = (m) async => shared = m.isEmpty ? null : m;
    MailService.subscribe = (t, on) async => topics[t] = on;
  });

  tearDownAll(() async {
    if (!built) return;
    relay.kill();
    await relay.exitCode;
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  String secret() => File('${tmp.path}/drive/mail/in.secret').readAsStringSync().trim();

  Future<Map<String, dynamic>> inbound(String from, String to, String raw) async {
    final r = await http.post(Uri.parse('$base/mail/in'), headers: {'x-mail-secret': secret(), 'x-mail-from': from, 'x-mail-to': to}, body: utf8.encode(raw));
    expect(r.statusCode, 200, reason: r.body);
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  List<Map<String, dynamic>> sink() {
    final d = Directory('${tmp.path}/sink');
    if (!d.existsSync()) return [];
    final files = d.listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path));
    return [for (final f in files) jsonDecode(f.readAsStringSync()) as Map<String, dynamic>];
  }

  Future<void> until(String what, bool Function() ok) async {
    for (var i = 0; i < 100 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(ok(), true, reason: what);
  }

  const raw1 = 'From: "Asha K" <asha@gmail.com>\r\nTo: akhil@peerx.win\r\nSubject: =?UTF-8?B?RGlubmVyIPCfjZU=?=\r\nDate: Sat, 26 Dec 2026 10:00:00 +0000\r\nMessage-ID: <m1@gmail.com>\r\nMIME-Version: 1.0\r\n'
      'Content-Type: multipart/alternative; boundary="b"\r\n\r\n--b\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nAre we still on for Friday?\r\n--b\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>Are we still on for <b>Friday</b>?</p>\r\n--b--\r\n';

  test('setup, receiving, aliases, threads', () async {
    if (!built) return;
    await store.register('');
    await mail.start();
    expect(mail.status, MailStatus.notSetUp);
    expect((await mail.check('akhil')).free, true);
    expect((await mail.check('admin')).free, false);
    expect(await mail.setup('Akhil', cloud: false), isNull);
    expect(mail.status, MailStatus.ready);
    expect(mail.mailAddresses.single.email, 'akhil@peerx.win');
    expect(mail.mainInbox, 'akhil');
    expect(topics[mail.topic], true, reason: 'its own push channel');
    expect(shared?['k'], isNotNull);
    expect(shared?['snd'], 'mail_letter', reason: 'its own default sound');
    // The welcome email waits in the inbox; set aside for the counts below.
    final hello = mail.threads('inbox', 'akhil').single;
    expect(hello.subject, 'Welcome to PeerX Mail');
    await mail.deleteThread(hello.thread);

    expect(await inbound('asha@gmail.com', 'akhil@peerx.win', raw1), {'ok': true});
    // Coming back to the app: the server says one is waiting.
    await mail.refreshMe();
    expect(mail.waitingCount, 1);
    expect(mail.unreadTotal, 1, reason: 'waiting mail shows before it is fetched');
    await mail.sync();
    expect(mail.waitingCount, 0, reason: 'fetched: no longer waiting');
    final rows = mail.threads('inbox', 'akhil');
    expect(rows.length, 1);
    expect(rows.single.subject, 'Dinner 🍕');
    expect(rows.single.fromName, 'Asha K');
    expect(rows.single.snippet, 'Are we still on for Friday?');
    expect(mail.unread('akhil'), 1);
    expect(mail.unreadTotal, 1, reason: 'one email, counted once');
    await mail.markThread(rows.single.thread, read: true);
    expect(mail.unreadTotal, 0, reason: 'read: gone without reopening the app');
    await mail.markThread(rows.single.thread, read: false);
    // Not kept on the server once taken.
    expect((await store.api.mailJson('GET', '/mail/waiting?sid=${mail.sid}'))['items'], isEmpty);
    // Stored sealed on the phone.
    final files = Directory('${tmp.path}/mailbox').listSync(recursive: true).whereType<File>();
    for (final f in files) {
      expect(utf8.decode(f.readAsBytesSync(), allowMalformed: true).contains('Friday'), false, reason: '${f.path} is readable');
    }

    // A random alias: mail to it shows in that inbox.
    final (err, alias) = await mail.newAlias('akhil');
    expect(err, isNull);
    expect(await inbound('shop@store.com', '$alias@peerx.win', 'From: Store <shop@store.com>\r\nTo: $alias@peerx.win\r\nSubject: Order\r\nMessage-ID: <o1@store.com>\r\n\r\nShipped.\r\n'), {'ok': true});
    await mail.sync();
    expect(mail.threads('inbox', 'akhil').length, 2);
    expect(mail.threads('inbox', 'akhil').first.rcpt, '$alias@peerx.win');
    // Switched off: turned away.
    await mail.updateAlias(alias, on: false);
    expect((await inbound('x@y.com', '$alias@peerx.win', 'From: x@y.com\r\nSubject: no\r\n\r\nno\r\n'))['reject'], isNotNull);

    // A reply to Asha threads with her email.
    await mail.markThread(rows.single.thread, read: true);
    expect(mail.unread('akhil'), 1);
  });

  test('sending: outside signed and sent, PeerX to PeerX end to end, replies thread', () async {
    if (!built) return;
    // A second person on the same server (Asha), with her own Cloud account.
    final code = (await store.api.makeInvite(200 * 1024 * 1024))['code'] as String;
    final ashaKeys = await CloudKeys.create();
    final asha = CloudApi(base);
    await asha.register(ashaKeys, code);
    final ashaMail = await MailKeys.fromCloudSeed(ashaKeys.seed);
    await asha.mailJson('POST', '/mail/setup', {'pub': ashaMail.publicB64});
    await asha.mailJson('POST', '/mail/address', {'name': 'asha', 'kind': 'mail'});
    await asha.mailJson('POST', '/mail/session', {'sid': 'asha-phone-aaaaaaaaaaaa'});
    expect(await mail.allPeerx(['asha@peerx.win']), true);
    expect(await mail.allPeerx(['asha@peerx.win', 'x@gmail.com']), false);

    final err = await mail.send(MailDraft(from: 'akhil@peerx.win', to: ['Asha <asha@peerx.win>', 'friend@gmail.com'], subject: 'Plans', body: 'See you at 8'));
    expect(err, isNull);
    await until('the outside copy goes out', () => sink().any((m) => (m['to'] as List).contains('friend@gmail.com')));
    final out = sink().firstWhere((m) => (m['to'] as List).contains('friend@gmail.com'));
    expect(out['from'], 'akhil@peerx.win');
    expect(out['raw'] as String, contains('See you at 8'));
    expect((out['to'] as List).contains('asha@peerx.win'), false, reason: "Asha's copy never leaves the server");
    // Asha gets hers sealed by my phone: only her key opens it.
    final w = (await asha.mailJson('GET', '/mail/waiting?sid=asha-phone-aaaaaaaaaaaa'))['items'] as List;
    expect(w.length, 1);
    final blob = await asha.mailBytes('GET', '/mail/waiting/${w.first['id']}?sid=asha-phone-aaaaaaaaaaaa');
    final opened = MailCrypto.unpack(await MailCrypto.open(ashaMail, blob));
    expect(opened.head['e2e'], true);
    expect(utf8.decode(opened.raw), contains('See you at 8'));
    // My copy, in Sent.
    final sent = mail.threads('sent', 'akhil');
    expect(sent.single.subject, 'Plans');
    expect(sent.single.e2e, false, reason: 'one recipient was outside PeerX');

    // Asha answers (through the server, from her own address).
    final mid = sent.single.messageId;
    final reply = 'From: Asha <asha@peerx.win>\r\nTo: akhil@peerx.win\r\nSubject: Re: Plans\r\nIn-Reply-To: <$mid>\r\nReferences: <$mid>\r\nMessage-ID: <r1@peerx.win>\r\n\r\nPerfect!\r\n';
    final head = utf8.encode(jsonEncode({'from': 'asha@peerx.win', 'parts': [{'kind': 'raw', 'to': ['akhil@peerx.win'], 'len': utf8.encode(reply).length}]}));
    await asha.mailBytes('POST', '/mail/send?sid=asha-phone-aaaaaaaaaaaa', Uint8ListBuilder.frame(head, utf8.encode(reply)));
    await mail.sync();
    final t = mail.thread(sent.single.thread);
    expect(t.length, 2, reason: 'the reply joins the conversation');
    expect(t.last.text.trim(), 'Perfect!');

    // Not mine to send from.
    expect(await mail.send(MailDraft(from: 'asha@peerx.win', to: ['x@gmail.com'], subject: 's', body: 'b')), isNotNull);
  });

  test('forwarding: confirmed once, straight through', () async {
    if (!built) return;
    expect(await mail.newAddress('akhil-fwd', forwarding: true, dest: 'me@example.com'), isNull);
    await until('a confirmation goes out', () => sink().any((m) => (m['raw'] as String).contains('Confirm forwarding')));
    final token = RegExp(r'mail/confirm/([A-Za-z0-9_-]+)').firstMatch(sink().lastWhere((m) => (m['raw'] as String).contains('Confirm forwarding'))['raw'] as String)![1]!;
    expect((await http.get(Uri.parse('$base/mail/confirm/$token'))).body, contains('Confirmed'));
    await mail.refreshMe();
    expect(mail.dests.single.confirmed, true);
    final before = sink().length;
    expect(await inbound('news@shop.com', 'akhil-fwd@peerx.win', 'From: news@shop.com\r\nTo: akhil-fwd@peerx.win\r\nSubject: Deal\r\n\r\n50% off\r\n'), {'ok': true});
    await until('forwarded', () => sink().length > before);
    final f = sink().last;
    expect(f['to'], ['me@example.com']);
    expect(f['from'], 'bounces@peerx.win');
    expect(f['raw'] as String, contains('50% off'));
    expect(mail.threads('inbox', MailService.allInboxes).any((m) => m.subject == 'Deal'), false, reason: 'forwarded mail is never kept');
  });

  test('another device takes over: this one hands its mail across, then can take it back', () async {
    if (!built) return;
    final count = mail.box!.msgs.length;
    expect(count, greaterThan(2));
    // The iPad, asking for everything.
    await store.api.mailJson('POST', '/mail/session', {'sid': 'ipad-aaaaaaaaaaaaaaaa', 'take': 'move', 'have': <String>[]});
    await mail.start();
    await until('this phone notices', () => mail.status == MailStatus.elsewhere);
    await until('and sends its mail across', () => !mail.movingOut);
    final items = (await store.api.mailJson('GET', '/mail/waiting?sid=ipad-aaaaaaaaaaaaaaaa'))['items'] as List;
    expect(items.length, count);
    final keys = await MailKeys.fromCloudSeed(store.keys!.seed);
    final one = MailCrypto.unpack(await MailCrypto.open(keys, await store.api.mailBytes('GET', '/mail/waiting/${items.first['id']}?sid=ipad-aaaaaaaaaaaaaaaa')));
    expect(one.head['k'], 'move');
    expect(await mail.send(MailDraft(from: 'akhil@peerx.win', to: ['x@gmail.com'], subject: 's', body: 'b')), isNotNull, reason: 'signed out of Mail here');
    // Back on this phone, "Just send".
    expect(await mail.useHere(bring: false), isNull);
    expect(mail.status, MailStatus.ready);
    expect(mail.box!.msgs.length, count, reason: 'kept its own mail');
  });

  test('a notification preview opens on the phone; addresses can be quiet or off', () async {
    if (!built) return;
    final keys = await MailKeys.fromCloudSeed(store.keys!.seed);
    final sealed = await MailCrypto.seal(keys.publicKey, utf8.encode('Asha K\nDinner\nakhil+x@peerx.win'));
    final p = await MailNotify.preview(shared!, base64Encode(sealed));
    expect(p?.title, 'Asha K');
    expect(p?.body, 'Dinner');
    await mail.setNotifyFor('akhil', 'quiet');
    expect(shared!['quiet'], ['akhil']);
    await mail.setNewSound('mail_bloom');
    expect(shared!['snd'], 'mail_bloom');
  });

  test('mail in PeerX Cloud: kept there sealed and hidden from the browser', () async {
    if (!built) return;
    expect(await mail.setMode(true), isNull);
    for (var i = 0; i < 100 && store.hiddenItems.where((x) => x.name.startsWith('mail-')).length < mail.box!.msgs.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await store.refresh();
    }
    expect(store.hiddenItems.where((x) => x.name.startsWith('mail-')).length, mail.box!.msgs.length);
    expect(store.inFolder('').any((x) => x.meta.hidden), false);
    expect(await mail.setMode(false), isNull);
    for (var i = 0; i < 50 && store.hiddenItems.isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await store.refresh();
    }
    expect(store.hiddenItems, isEmpty, reason: 'back on this device only: the Cloud copies go');
  });

  test('admin: Mail can be switched off for someone, and their mail is turned away', () async {
    if (!built) return;
    final ov = await store.api.overview();
    final me = (ov['people'] as List).firstWhere((p) => p['id'] == store.id);
    expect(me['mailAddresses'], isNull, reason: 'no counts on the admin screen (build 103)');
    await store.api.mailJson('POST', '/cloud/admin/mail', {'id': store.id, 'off': true});
    expect((await inbound('x@y.com', 'akhil@peerx.win', 'From: x@y.com\r\nSubject: s\r\n\r\nb\r\n'))['reject'], isNotNull);
    await store.api.mailJson('POST', '/cloud/admin/mail', {'id': store.id, 'off': false});
    expect(await inbound('x@y.com', 'akhil@peerx.win', 'From: x@y.com\r\nSubject: s\r\n\r\nb\r\n'), {'ok': true});
  });

  test('a computer: the phone says yes to its code; only that browser can open the keys; signed out from the phone', () async {
    if (!built) return;
    // The browser's one-time key and its code.
    final browser = await X25519().newKeyPair();
    final pub = (await browser.extractPublicKey()).bytes;
    final st = jsonDecode((await http.post(Uri.parse('$base/web/start'), headers: {'content-type': 'application/json'}, body: jsonEncode({'pub': base64Url.encode(pub).replaceAll('=', ''), 'kind': 'm', 'label': 'Safari on macOS'}))).body) as Map;
    final code = 'pxweb:1:m:${st['pid']}:${base64Url.encode(pub).replaceAll('=', '')}';
    final link = WebLink.parse(code)!;
    expect(link.mail, true);
    expect(WebLink.parse('pxweb:1:x:${st['pid']}:abc'), isNull);
    expect(WebLink.parse('https://example.com'), isNull);
    final waiting = http.get(Uri.parse('$base/web/wait/${st['pid']}'));
    expect(await WebLogin.approve(link, const Duration(hours: 1)), isNull);
    final w = jsonDecode((await waiting).body) as Map;
    expect(w['sid'], isNotNull);
    // Only the browser's key opens the box: the files key and the mail key, never the Cloud key itself.
    final seed = await browser.extractPrivateKeyBytes();
    final opened = jsonDecode(utf8.decode(await MailCrypto.open(MailKeys.forNotify(seed, browser, pub), base64Decode(w['box'] as String)))) as Map;
    expect(base64Decode(opened['fk'] as String), store.keys!.files);
    expect(opened['mp'], mail.webPayload()!['mp']);
    expect(opened['id'], store.id);
    expect(opened.containsKey('seed'), false);
    expect(jsonEncode(opened).contains(base64Encode(store.keys!.seed)), false, reason: 'the Cloud key stays on the phone');
    expect((opened['until'] as num) > DateTime.now().millisecondsSinceEpoch, true);
    final list = await WebLogin.sessions();
    expect(list.single.label, 'Safari on macOS');
    expect(list.single.kind, 'm');
    await WebLogin.end(list.single.id);
    expect(await WebLogin.sessions(), isEmpty);
    // The same code can't be used again.
    expect(await WebLogin.approve(link, null), isNotNull);
  });

  test('Cloud records: sealed on one phone, the same on another; the later change wins; deletes reach everyone', () async {
    if (!built) return;
    final dirA = Directory('${tmp.path}/recA'), dirB = Directory('${tmp.path}/recB');
    CloudRecords.dir = () async => dirA;
    final a = CloudRecords('notes');
    await a.put({'id': 'note-aaaaaaaaaa', 'html': '<b>Milk</b>', 'text': 'Milk'});
    await a.sync();
    expect(a.pendingCount, 0);
    // The Pi has only scrambled data.
    final raw = await store.api.mailJson('GET', '/cloud/r/notes?since=0');
    expect(jsonEncode(raw).contains('Milk'), false);
    CloudRecords.dir = () async => dirB;
    final b = CloudRecords('notes');
    await b.sync();
    expect(b.items['note-aaaaaaaaaa']!['text'], 'Milk');
    await b.put({...b.items['note-aaaaaaaaaa']!, 'text': 'Milk and eggs'});
    await b.sync();
    CloudRecords.dir = () async => dirA;
    await a.sync();
    expect(a.items['note-aaaaaaaaaa']!['text'], 'Milk and eggs');
    await a.remove('note-aaaaaaaaaa');
    await a.sync();
    CloudRecords.dir = () async => dirB;
    await b.sync();
    expect(b.items, isEmpty);
  });

  test('Shield: a blind pass from the Pi, swapped for a private session; lookups blocked or answered', () async {
    if (!built) return;
    Shield.shieldHost = base;
    String? passes;
    Shield.readPasses = () async => passes;
    Shield.writePasses = (v) async => passes = v;
    final calls = <String, Object?>{};
    Shield.native = (m, [a]) async {
      calls[m] = a;
      return m == 'stats' ? {'day': '', 'blocked': 0} : true;
    };
    final s = Shield.instance;
    await s.setOn(true);
    expect(s.error, '', reason: '${s.error} ${s.lastError}');
    final cfg = calls['privateStart'] as Map;
    expect(cfg['url'], '$base/shield/q');
    // A lookup through the session, as the phone's tunnel does it.
    Future<bool> blocked(String name) async {
      final q = <int>[0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0];
      for (final l in name.split('.')) {
        q..add(l.length)..addAll(utf8.encode(l));
      }
      q.addAll([0, 0, 1, 0, 1]);
      final key = SecretKey(base64Decode(cfg['key'] as String));
      final box = await AesGcm.with256bits().encrypt(q, secretKey: key, aad: utf8.encode('px-shield-q'));
      final r = await http.post(Uri.parse('$base/shield/q'), headers: {'x-sid': cfg['sid'] as String}, body: [...box.nonce, ...box.cipherText, ...box.mac.bytes]);
      expect(r.statusCode, 200);
      final b = r.bodyBytes;
      final plain = await AesGcm.with256bits().decrypt(SecretBox(b.sublist(12, b.length - 16), nonce: b.sublist(0, 12), mac: Mac(b.sublist(b.length - 16))), secretKey: key, aad: utf8.encode('px-shield-a'));
      return plain[0] == 1;
    }

    expect(await blocked('ads.example.com'), true);
    expect(await blocked('cdn.tracker.net'), true);
    expect(await blocked('peerx.win'), false);
    // Tomorrow's pass is already here, fetched a day early.
    expect((jsonDecode(passes!) as Map).length, 2);
    await s.setOn(false);
    expect(calls.containsKey('privateStop'), true);
  });
}

/// [u32 length][head][body], as the phone frames a send.
class Uint8ListBuilder {
  static Uint8List frame(List<int> head, List<int> body) => Uint8List.fromList([(head.length >> 24) & 255, (head.length >> 16) & 255, (head.length >> 8) & 255, head.length & 255, ...head, ...body]);
}
