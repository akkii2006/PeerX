// Build 82: crash fixes, the worker, no addresses on screen or in logs, Cloud
// IDs, short link codes, shared folder cards, chat link sealing, voicemail.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:peerx/core/attachments/attachment.dart';
import 'package:peerx/core/calls/call_service.dart';
import 'package:peerx/core/calls/call_voice.dart';
import 'package:peerx/core/calls/voicemail.dart';
import 'package:peerx/core/chatlinks/chat_link_service.dart';
import 'package:peerx/core/cloud/cloud_crypto.dart';
import 'package:peerx/core/cloud/cloud_keys.dart';
import 'package:peerx/core/cloud/cloud_shares.dart';
import 'package:peerx/core/cloud/short_link.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/diagnostics/error_log.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/notifications/push_preview.dart';
import 'package:peerx/core/server/server_registry.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/core/worker/bg.dart';
import 'package:peerx/data/db/database.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const asha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const key = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';

int _double(int x) => x * 2;
int _boom() => throw const FormatException('nope');

void main() {
  late AppDatabase db;
  setUp(() async {
    PathProviderPlatform.instance = _Paths(Directory.systemTemp.createTempSync('b82').path);
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: me, publicKey: key);
  });
  tearDown(() => db.close());

  group('crash fixes', () {
    test('candidates get their section mid even when it comes after them (WebRTC order)', () {
      const sdp = 'v=0\r\n'
          'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'
          'a=candidate:1 1 udp 2122260223 10.0.0.2 50000 typ host\r\n'
          'a=candidate:2 1 udp 1686052607 1.2.3.4 50001 typ srflx\r\n'
          'a=mid:0\r\n'
          'm=video 9 UDP/TLS/RTP/SAVPF 96\r\n'
          'a=mid:1\r\n'
          'a=candidate:3 1 udp 2122260223 10.0.0.2 50002 typ host\r\n';
      final c = candidatesInSdp(sdp);
      expect(c.length, 3);
      expect(c.map((x) => x.sdpMid).toList(), ['0', '0', '1']);
      expect(c.map((x) => x.sdpMLineIndex).toList(), [0, 0, 1]);
      expect(c.every(iceUsable), true);
    });

    test('a section with no mid gives no candidates; unusable ones are refused', () {
      const sdp = 'm=audio 9 X 1\r\na=candidate:1 1 udp 1 10.0.0.2 1 typ host\r\n';
      expect(candidatesInSdp(sdp), isEmpty);
      expect(iceUsable(RTCIceCandidate('candidate:1', null, 0)), false);
      expect(iceUsable(RTCIceCandidate('candidate:1', '', 0)), false);
      expect(iceUsable(RTCIceCandidate('candidate:1', '0', null)), false);
      expect(iceUsable(RTCIceCandidate(null, '0', 0)), false);
      expect(iceUsable(RTCIceCandidate('candidate:1', '0', 0)), true);
    });

    test('the iPhone grace timer cannot overflow (DBL_MAX)', () {
      final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(swift.contains('return left.isFinite ? Int(left) : 30'), false);
      expect(swift.contains('return Int(min(left, 30))'), true);
    });

    test('the long-lived worker runs jobs, many at once, and passes errors back', () async {
      expect(await bg(() => _double(21)), 42);
      final many = await Future.wait([for (var i = 0; i < 40; i++) bg(() => _double(i))]);
      expect(many, [for (var i = 0; i < 40; i++) i * 2]);
      await expectLater(bg(_boom), throwsA(isA<FormatException>()));
      final bytes = Uint8List.fromList(List.generate(300000, (i) => i % 251));
      final k = randomBytes(32);
      final sealed = await cloudSeal(k, bytes);
      expect(await cloudOpen(k, sealed), bytes);
    });
  });

  group('no server addresses', () {
    test('the error log keeps no host names or IPs, and still keeps file names', () {
      final t = ErrorLog.clean('Cannot reach peerx-relay.tailef5b81.ts.net and relay.peerx.win at 192.168.1.5:9001 [fe80::1:2:3:4] in server_link.dart:200');
      expect(t.contains('ts.net'), false);
      expect(t.contains('peerx.win'), false);
      expect(t.contains('192.168'), false);
      expect(t.contains('fe80'), false);
      expect(t.contains('server_link.dart'), true);
    });

    test('routes are named Old and New, never by address', () {
      expect(routeName('wss://peerx-relay.tailef5b81.ts.net'), 'Old route');
      expect(routeName('wss://relay.peerx.win'), 'New route');
      expect(routeName('wss://example.com'), 'Server');
    });

    test('the Servers screens show no addresses and no Last call', () {
      final src = File('lib/features/you/settings_pages.dart').readAsStringSync();
      final server = src.substring(src.indexOf('class ServerPage'), src.indexOf('class AboutPage'));
      expect(server.contains('.host'), false);
      expect(server.contains('message: _reg.isManaged(e.url) ? null : e.url'), false);
      expect(server.contains('Last call'), false);
      expect(server.contains('lastTiming'), false);
      expect(server.contains('routeName('), true);
      final link = File('lib/core/relay/server_link.dart').readAsStringSync();
      expect(link.contains("Cannot reach \${Uri.tryParse(url)?.host"), false);
    });
  });

  group('PeerX Cloud', () {
    test('Cloud IDs start PeerX-; the old c- form still names the same account', () async {
      final k = await CloudKeys.fromSeed(Uint8List.fromList(List.filled(32, 7)));
      expect(k.id, matches(RegExp(r'^PeerX-[0-9a-f]{20}$')));
      expect(k.legacyId, 'c-${k.id.substring(6)}');
      expect(k.isId(k.id), true);
      expect(k.isId(k.legacyId), true);
      expect(k.isId(k.id.toUpperCase()), true);
      expect(k.isId('PeerX-00000000000000000000'), false);
    });

    test('a folder meta keeps its share id, key and who added things', () async {
      final fk = randomBytes(32);
      final m = CloudMeta(kind: 'folder', name: 'Trip', added: 1, share: 'AAAAAAAAAAAAAAAA', shareKey: randomBytes(32), by: 'Asha');
      final back = await CloudMeta.open(fk, await m.seal(fk));
      expect(back!.isShared, true);
      expect(back.share, 'AAAAAAAAAAAAAAAA');
      expect(back.shareKey, m.shareKey);
      expect(back.by, 'Asha');
      expect(back.copy(name: 'Trip 2').share, 'AAAAAAAAAAAAAAAA');
      final plain = await CloudMeta.open(fk, await const CloudMeta(kind: 'folder', name: 'x', added: 1).seal(fk));
      expect(plain!.isShared, false);
    });

    test('folder invite cards round-trip and preview as a shared folder', () {
      final k = randomBytes(32);
      final text = FolderInvite('BBBBBBBBBBBBBBBB', k, 'Trip').encode();
      final p = FolderInvite.parse(text)!;
      expect(p.invite, 'BBBBBBBBBBBBBBBB');
      expect(p.key, k);
      expect(p.name, 'Trip');
      expect(messagePreview(text), 'Shared folder');
      expect(FolderInvite.parse('hello'), isNull);
      expect(FolderInvite.parse('$folderInvitePrefix{"i":"x","k":"AA","n":"a"}'), isNull);
    });

    test('short link codes: 5 letters/digits, never a reserved name', () {
      for (var i = 0; i < 300; i++) {
        final c = newShortCode();
        expect(c, matches(RegExp(r'^[a-z0-9]{5}$')));
        expect(['relay', 'cloud', 'admin'].contains(c), false);
      }
      expect(cleanUrl('example.com/a'), 'https://example.com/a');
      expect(cleanUrl('http://x.y'), 'http://x.y');
      expect(cleanUrl('javascript:alert(1)'), isNull);
      expect(cleanUrl('ftp://x.y'), isNull);
      expect(cleanUrl('nothing'), isNull);
      expect(carriesSecret('https://public.peerx.win/s/abc#k=xyz'), true);
      expect(carriesSecret('https://example.com/#top'), false);
    });

    test('short links seal the same way the browser page opens them', () async {
      final s = await sealShort('k3x9q', 'https://example.com/a?b=1', '');
      // The same tag Node and the page get (PBKDF2-SHA256, 100000 rounds).
      expect(s.tag, '092tQezhf_4e8dyNR6O8Nw');
      expect(await openShort('k3x9q', s.ct, ''), 'https://example.com/a?b=1');
      final p = await sealShort('k3x9q', 'https://example.org', 'pw');
      expect(p.tag, s.tag);
      expect(await openShort('k3x9q', p.ct, 'pw'), 'https://example.org');
      await expectLater(openShort('k3x9q', p.ct, 'wrong'), throwsA(anything));
    });
  });

  group('chat links', () {
    test('sealed messages open with the same key, and nothing else', () async {
      final k = randomBytes(32);
      final sealed = await ChatLinkService.sealForTest(k, {'k': 'text', 'text': 'hi'});
      final raw = base64Decode(sealed);
      expect(jsonDecode(utf8.decode(await ChatLinkService.openForTest(k, raw))), {'k': 'text', 'text': 'hi'});
      await expectLater(ChatLinkService.openForTest(randomBytes(32), raw), throwsA(anything));
    });

    test('a visitor says hello, writes and sends a file; ended links leave nothing', () async {
      final s = ChatLinkService.instance..resetForTests();
      final dir = Directory.systemTemp.createTempSync('wc');
      ChatLinkService.filesDir = () async => dir;
      ChatLinkService.topics = (_, __) async {};
      await s.load();
      final k = randomBytes(32);
      final link = ChatLink(id: 'AAAAAAAAAAAAAAAA', secret: 's' * 24, topic: 'cl_x', key: k, at: 1, expires: DateTime.now().millisecondsSinceEpoch + 60000, temp: true, name: 'Anonymous');
      s.links.add(link);
      Future<void> frame(Map<String, dynamic> o) async =>
          s.debugFrame(jsonEncode({'t': 'm', 'l': link.id, 'v': 'BBBBBBBBBBBBBBBB', 'd': await ChatLinkService.sealForTest(k, o), 'at': 5}));
      await frame({'k': 'hey', 'name': 'Guest 1'});
      await frame({'k': 'text', 'id': '1', 'text': 'hello'});
      await frame({'k': 'text', 'id': '1', 'text': 'hello'});
      final bytes = utf8.encode('file body');
      await frame({'k': 'file', 'id': 'f1', 'n': 'a.txt', 'm': 'text/plain', 's': bytes.length, 'i': 0, 'of': 1, 'b': base64Encode(bytes)});
      // A wrong key is ignored.
      await s.debugFrame(jsonEncode({'t': 'm', 'l': link.id, 'v': 'BBBBBBBBBBBBBBBB', 'd': await ChatLinkService.sealForTest(randomBytes(32), {'k': 'text', 'id': '2', 'text': 'x'})}));
      expect(s.chats.length, 1);
      final c = s.chats.single;
      expect(c.name, 'Guest 1');
      expect(c.messages.length, 2);
      expect(c.messages.first.text, 'hello');
      expect(File(c.messages.last.file!).readAsStringSync(), 'file body');
      expect(c.unread, 2);
      // The server says it ended: link, chat and file go.
      await s.debugFrame(jsonEncode({'t': 'gone', 'l': link.id}));
      expect(s.links, isEmpty);
      expect(s.chats, isEmpty);
      expect(dir.listSync(), isEmpty);
    });

    test('links and chats are saved encrypted on the phone', () async {
      final s = ChatLinkService.instance..resetForTests();
      ChatLinkService.topics = (_, __) async {};
      await s.load();
      s.links.add(ChatLink(id: 'CCCCCCCCCCCCCCCC', secret: 's' * 24, topic: 'cl_y', key: randomBytes(32), at: 1, expires: 0, temp: false, name: 'Akhil'));
      s.markRead(WebChat(link: 'x', visitor: 'y', unread: 1));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final raw = SettingsService().rawString('chat_links_v1') ?? '';
      expect(raw.isNotEmpty, true);
      expect(raw.contains('Akhil'), false);
      expect(LocalCrypt.isEncrypted(raw), true);
    });
  });

  group('calls', () {
    test('each prompt has a male and a female clip; Male is the default', () {
      expect(AppPrefs.instance.i('callVoice'), 0);
      for (final p in CallPrompt.values) {
        expect(File(CallVoice.asset(p, voice: 0)).existsSync(), true, reason: p.name);
        expect(File(CallVoice.asset(p, voice: 1)).existsSync(), true, reason: p.name);
      }
      expect(CallVoice.asset(CallPrompt.busy), 'assets/voice/m_busy.m4a');
      expect(File('pubspec.yaml').readAsStringSync().contains('- assets/voice/'), true);
    });

    test('a voicemail from someone is listed under Calls; mine and voice messages are not', () async {
      String ref(String name) => AttachmentInfo(kind: 'audio', name: name, mime: 'audio/mp4', size: 3, path: 'x.m4a', durationMs: 4000).toRef();
      await db.messagesDao.insertMessage(MessagesCompanion(
        conversationId: const Value(asha), fromId: const Value(asha), ciphertext: const Value(''),
        plaintext: Value(ref('voicemail_1.m4a')), sentAt: const Value(10), messageId: const Value('vm1'),
      ));
      await db.messagesDao.insertMessage(MessagesCompanion(
        conversationId: const Value(asha), fromId: const Value(me), ciphertext: const Value(''),
        plaintext: Value(ref('voicemail_2.m4a')), sentAt: const Value(11), messageId: const Value('vm2'),
      ));
      await db.messagesDao.insertMessage(MessagesCompanion(
        conversationId: const Value(asha), fromId: const Value(asha), ciphertext: const Value(''),
        plaintext: Value(ref('voice_3.m4a')), sentAt: const Value(12), messageId: const Value('v3'),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final l = Voicemails.instance.all();
      expect(l.map((v) => v.id).toList(), ['vm1']);
      expect(Voicemails.instance.unheard, 1);
      await Voicemails.instance.markHeard('vm1');
      expect(Voicemails.instance.unheard, 0);
      expect((await Voicemails.instance.info('vm1'))!.label, 'Voicemail');
      expect(attachmentPushPreview(kind: 'audio', name: 'voicemail_1.m4a'), contains('voicemail'));
      expect(attachmentPushPreview(kind: 'audio', name: 'voice_1.m4a'), contains('voice message'));
      await Voicemails.instance.delete('vm1');
      expect(Voicemails.instance.all(), isEmpty);
      expect(await db.messagesDao.getByMessageId('vm1'), isNull);
    });
  });
}
