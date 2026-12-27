// Build 87: link taps, the unread count, polls, For You (Top and Latest),
// On this day, PeerZ layout settings, avatars, effects and lenses.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/polls/poll.dart';
import 'package:peerx/core/polls/polls.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/data/db/database.dart';
import 'package:peerx/design/widgets/linkified_text.dart';
import 'package:peerx/peerz/pz_avatar.dart';
import 'package:peerx/peerz/pz_face.dart';
import 'package:peerx/peerz/pz_fx.dart';
import 'package:peerx/peerz/pz_rank.dart';
import 'package:peerx/peerz/pz_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pz_e2e_test.dart' show MemoryHost;

const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const asha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const ravi = 'cccccccccccccccccccccccccccccccc';
const gone = 'dddddddddddddddddddddddddddddddd';
const key = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';

class _MemPolls implements PollBackend {
  String? v;
  @override
  String? read() => v;
  @override
  Future<void> write(String value) async => v = value;
}

void main() {
  late AppDatabase db;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    AppPrefs.instance.load();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: me, publicKey: key);
  });
  tearDown(() => db.close());

  var n = 0;
  Future<void> msg(String conv, String from, {bool read = false, int? at, String text = 'hi', String? id}) => db.messagesDao.insertMessage(MessagesCompanion(
        conversationId: Value(conv),
        fromId: Value(from),
        ciphertext: const Value(''),
        plaintext: Value(text),
        sentAt: Value(at ?? DateTime.now().millisecondsSinceEpoch),
        read: Value(read),
        messageId: Value(id ?? 'm${n++}'),
      ));
  Future<void> contact(String id, {String status = 'active'}) => db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: id, publicKey: key, status: Value(status), createdAt: 1));

  group('links', () {
    testWidgets('a link tap opens straight away, even inside a bubble that listens for double taps', (t) async {
      var taps = 0, doubles = 0;
      final r = LinkTapRecognizer()..onTap = () => taps++;
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: GestureDetector(
            onDoubleTap: () => doubles++,
            onLongPress: () {},
            child: Text.rich(TextSpan(text: 'example.com', recognizer: r, style: const TextStyle(fontSize: 30))),
          ),
        ),
      ));
      await t.tap(find.byType(RichText));
      await t.pump(); // no waiting for the double-tap timeout
      expect(taps, 1);
      await t.pump(const Duration(seconds: 1));
      expect(doubles, 0);
      r.dispose();
    });

    testWidgets('a redraw does not throw away the link\'s tap handler', (t) async {
      final key = GlobalKey<State<StatefulWidget>>();
      late StateSetter redraw;
      var count = 0;
      await t.pumpWidget(MaterialApp(
        home: StatefulBuilder(builder: (context, set) {
          redraw = set;
          count++;
          return LinkifiedText(key: key, text: 'see example.com now', style: const TextStyle(), linkStyle: const TextStyle());
        }),
      ));
      TapGestureRecognizer? recognizer() {
        final rich = t.widget<RichText>(find.byType(RichText));
        GestureRecognizer? found;
        rich.text.visitChildren((s) {
          if (s is TextSpan && s.recognizer != null) found = s.recognizer;
          return true;
        });
        return found as TapGestureRecognizer?;
      }

      final before = recognizer();
      expect(before, isNotNull);
      redraw(() {});
      await t.pump();
      expect(count, greaterThan(1));
      expect(identical(recognizer(), before), true);
    });
  });

  group('the unread count', () {
    test('counts only chats in the list, never my own messages, never hidden chats', () async {
      await contact(asha);
      await contact(ravi);
      await contact(gone, status: 'removed');
      await msg(asha, asha); // counts
      await msg(asha, me); // mine: never
      await msg(ravi, ravi); // hidden: no
      await msg(gone, gone); // removed: no
      await msg('ffffffffffffffffffffffffffffffff', 'ffffffffffffffffffffffffffffffff'); // no chat at all: no
      await msg(me, me); // chat with myself: no
      await db.chatPrefsDao.change(ravi, const ChatPrefsCompanion(hidden: Value(true)));
      expect(await db.messagesDao.getTotalUnread(me), 1);
    });

    test('stray unread messages are let go once, but nothing new or still waiting for a yes', () async {
      final old = DateTime.now().millisecondsSinceEpoch - 3600000;
      await contact(asha);
      await contact(gone, status: 'removed');
      await msg(asha, asha, at: old, id: 'keep1');
      await msg(gone, gone, at: old, id: 'stray1');
      await msg('eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', at: old, id: 'stray2');
      await msg('eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', id: 'new1'); // just now: a group may still be arriving
      await msg(asha, me, id: 'mine1');
      await db.into(db.peerRequests).insert(PeerRequestsCompanion.insert(id: 'r1', fromDeviceId: ravi, receivedAt: old));
      await msg(ravi, ravi, at: old, id: 'req1');
      final changed = await db.messagesDao.clearStrayUnread(me);
      expect(changed, 3); // stray1, stray2, mine1
      Future<bool> isRead(String id) async => (await db.messagesDao.getByMessageId(id))!.read;
      expect(await isRead('keep1'), false);
      expect(await isRead('stray1'), true);
      expect(await isRead('stray2'), true);
      expect(await isRead('new1'), false);
      expect(await isRead('mine1'), true);
      expect(await isRead('req1'), false);
    });
  });

  group('polls', () {
    test('made, sent as a card older apps can read, and opened again', () {
      expect(Poll.make('  ', ['a', 'b']), isNull);
      expect(Poll.make('Q', ['a']), isNull);
      expect(Poll.make('Q', ['a', 'A', ' ']), isNull, reason: 'the same choice twice is one choice');
      final p = Poll.make(' Lunch? ', ['Pizza', ' Dosa ', '', 'pizza', 'Sushi'], multi: true)!;
      expect(p.question, 'Lunch?');
      expect(p.options, ['Pizza', 'Dosa', 'Sushi']);
      final text = p.encode();
      expect(text, contains('Poll: Lunch?'));
      expect(text, contains('1. Pizza'));
      final back = Poll.parse(text)!;
      expect(back.options, p.options);
      expect(back.multi, true);
      expect(messagePreview(text), 'Poll: Lunch?');
      expect(Poll.parse('hello'), isNull);
      expect(Poll.parse('${pollPrefix}{"q":"x","o":["only one"]}'), isNull);
      expect(Poll.make('Q', [for (var i = 0; i < 11; i++) 'c$i']), isNull);
    });

    test('votes: one answer or many, changed, taken back, and nothing after the end', () async {
      final b = _MemPolls();
      final s = PollStore(b);
      const one = Poll('Q', ['a', 'b', 'c']);
      const many = Poll('Q', ['a', 'b', 'c'], multi: true);
      expect(await s.applyVote('p1', one, asha, [1]), true);
      expect(await s.applyVote('p1', one, ravi, [1]), true);
      expect(await s.applyVote('p1', one, me, [0, 1]), false, reason: 'one answer only');
      expect(await s.applyVote('p1', one, me, [3]), false, reason: 'no such choice');
      expect(await s.applyVote('p1', one, asha, [2]), true, reason: 'changed');
      expect(s.stateOf('p1').count(1), 1);
      expect(s.stateOf('p1').count(2), 1);
      expect(await s.applyVote('p1', one, asha, []), true, reason: 'taken back');
      expect(s.stateOf('p1').voters, 1);
      expect(await s.applyVote('p2', many, me, [0, 2, 2]), true);
      expect(s.stateOf('p2').votes[me], [0, 2]);
      await s.end('p1');
      expect(await s.applyVote('p1', one, me, [0]), false);
      expect(s.stateOf('p1').ended, true);
      // Kept on this phone across restarts.
      final again = PollStore(b);
      expect(again.stateOf('p1').ended, true);
      expect(again.stateOf('p2').votes[me], [0, 2]);
    });

    test('notes between phones are checked: only people in the chat vote, only the maker ends it', () async {
      await contact(asha);
      final poll = const Poll('Movie?', ['A', 'B']).encode();
      await msg(asha, me, text: poll, id: 'poll1', read: true);
      await Polls.receive(asha, const PollNote('poll1', vote: [1]).encode());
      expect(Polls.store.stateOf('poll1').votes[asha], [1]);
      // Someone else can't vote in our chat, or end it.
      await Polls.receive(ravi, const PollNote('poll1', vote: [0]).encode());
      expect(Polls.store.stateOf('poll1').votes.containsKey(ravi), false);
      await Polls.receive(asha, const PollNote('poll1', end: true).encode());
      expect(Polls.store.stateOf('poll1').ended, false, reason: 'asha did not make it');
      // In a group: members only.
      await db.groupsDao.upsertGroup(GroupsCompanion.insert(id: 'g1', name: 'G', ownerId: me, createdAt: 1));
      await db.groupsDao.replaceMembers('g1', [GroupMembersCompanion.insert(groupId: 'g1', deviceId: asha, publicKey: key)]);
      await msg('g1', asha, text: poll, id: 'poll2');
      await Polls.receive(asha, const PollNote('poll2', vote: [0], groupId: 'g1').encode());
      await Polls.receive(ravi, const PollNote('poll2', vote: [0], groupId: 'g1').encode());
      expect(Polls.store.stateOf('poll2').votes.keys.toSet(), {asha});
      await Polls.receive(asha, const PollNote('poll2', end: true, groupId: 'g1').encode());
      expect(Polls.store.stateOf('poll2').ended, true);
      // Junk is ignored.
      expect(PollNote.parse('${pollNotePrefix}{"p":"x"}'), isNull);
      expect(PollNote.parse('${pollNotePrefix}nope'), isNull);
    });
  });

  group('For You', () {
    const day = 86400000;
    final now = DateTime(2026, 12, 26, 12).millisecondsSinceEpoch;
    PzRankItem post(String id, String from, double hoursAgo, {PzKind kind = PzKind.photo, bool seen = false, int likes = 0, int comments = 0, bool mine = false}) =>
        PzRankItem(id: id, from: from, at: now - (hoursAgo * 3600000).round(), kind: kind, seen: seen, likes: likes, comments: comments, mine: mine);

    test('Latest is newest first', () {
      final r = rankLatest([post('a', 'x', 5), post('b', 'y', 1), post('c', 'z', 3)]);
      expect(r.map((p) => p.id), ['b', 'c', 'a']);
    });

    test('a close friend\'s new post beats an old busy one', () {
      final r = rankTop([post('old', 'stranger', 70, likes: 40, comments: 20), post('new', 'bestie', 2)], now: now, closeness: (id) => id == 'bestie' ? 8 : 0);
      expect(r.first.id, 'new');
    });

    test('nobody fills the top, never twice in a row, and quiet friends still show', () {
      final items = [
        for (var i = 0; i < 15; i++) post('b$i', 'bestie', i.toDouble()),
        for (var i = 0; i < 3; i++) post('o$i', 'other', 30.0 + i),
        for (var i = 0; i < 3; i++) post('q$i', 'quiet', 40.0 + i),
        for (var i = 0; i < 2; i++) post('t$i', 'third', 20.0 + i),
      ];
      final r = rankTop(items, now: now, closeness: (id) => id == 'bestie' ? 10 : (id == 'quiet' ? 0 : 3));
      expect(r.length, items.length, reason: 'nothing lost');
      final top = r.take(20).toList();
      for (var i = 1; i < 12; i++) {
        expect(top[i].from == top[i - 1].from, false, reason: 'back to back at $i: ${top.map((p) => p.from)}');
      }
      // While others are left, nobody takes more than about a third.
      expect(top.take(12).where((p) => p.from == 'bestie').length, lessThanOrEqualTo(6));
      expect(top.take(12).any((p) => p.from == 'quiet'), true);
    });

    test('blogs come up every few posts', () {
      final items = [for (var i = 0; i < 10; i++) post('p$i', 'u$i', i.toDouble()), post('blog', 'w', 12, kind: PzKind.blog)];
      final r = rankTop(items, now: now, closeness: (_) => 2);
      expect(r.indexWhere((p) => p.id == 'blog'), lessThan(6));
    });

    test('seen posts sink, new ones rise; the order holds still when nothing changes', () {
      final items = [post('seen', 'a', 1, seen: true), post('fresh', 'b', 3)];
      final r1 = rankTop(items, now: now, closeness: (_) => 2);
      expect(r1.first.id, 'fresh');
      final r2 = rankTop(items, now: now, closeness: (_) => 2);
      expect(r2.map((p) => p.id), r1.map((p) => p.id));
    });

    test('what I linger on and like counts, fades over a month, and survives a restart', () {
      final s = PzSignals();
      s.looked('a', PzKind.video, 8000, now);
      s.liked('a', PzKind.video, now);
      s.looked('b', PzKind.photo, 200, now);
      expect(s.person('a', now), greaterThan(2));
      expect(s.person('b', now), lessThan(0));
      expect(s.person('a', now + 30 * day), closeTo(s.person('a', now) / 2, 0.01));
      for (var i = 0; i < 4; i++) {
        s.opened('a', PzKind.video, now);
      }
      expect(s.kindLean(PzKind.video, now), greaterThan(0));
      final back = PzSignals.decode(s.encode());
      expect(back.person('a', now), closeTo(s.person('a', now), 0.01));
      expect(PzSignals.decode('junk').person('a', now), 0);
      // It moves the order.
      final r = rankTop([post('x', 'b', 2), post('y', 'a', 2)], now: now, closeness: (_) => 0, signals: s);
      expect(r.first.id, 'y');
    });

    test('On this day: my posts from this date in earlier years, newest year first', () {
      final today = DateTime(2027, 11, 20);
      final list = [DateTime(2026, 11, 20, 9), DateTime(2025, 11, 20), DateTime(2026, 11, 21), DateTime(2027, 11, 20)];
      final hits = onThisDay(list, (d) => d.millisecondsSinceEpoch, today);
      expect(hits, [DateTime(2026, 11, 20, 9), DateTime(2025, 11, 20)]);
    });
  });

  group('PeerZ layout', () {
    test('For You is always on, Separate tabs and Open to are remembered', () async {
      final pz = PeerZBase(MemoryHost('x', Directory.systemTemp.createTempSync('pz87'), 'ws://127.0.0.1:1'));
      await pz.host.write('pz_foryou', '0'); // an older build's "off"
      expect(pz.forYouOn, true);
      expect(pz.separateTabs, false);
      expect(pz.startPage, 'camera');
      await pz.setStartPage('foryou');
      expect(pz.startPage, 'foryou');
      await pz.setStartPage('blog');
      expect(pz.startPage, 'foryou', reason: 'Blog has no page of its own in the new layout');
      await pz.setSeparateTabs(true);
      expect(pz.startPage, 'blog');
      await pz.setStartPage('nonsense');
      expect(pz.startPage, 'camera');
      expect(pz.feedLatest, false);
      await pz.setFeedLatest(true);
      expect(pz.feedLatest, true);
    });
  });

  group('avatars', () {
    const before = [24, 12, 6, 24, 20, 12, 8, 6, 12, 8, 11, 14, 16, 20, 10, 8, 8, 6, 6, 7, 8, 21];

    test('every part only gained choices, so old avatars stay the same', () {
      expect(AvatarCfg.counts.length, AvatarCfg.fields.length);
      for (var i = 0; i < before.length; i++) {
        expect(AvatarCfg.counts[i], greaterThanOrEqualTo(before[i]), reason: AvatarCfg.fields[i]);
      }
      final old = AvatarCfg.parse('[3,2,1,23,19,11,7,5,11,7,10,13,15,19,9,7,7,5,5,6,7,20]')!;
      expect(old.v.take(22), [3, 2, 1, 23, 19, 11, 7, 5, 11, 7, 10, 13, 15, 19, 9, 7, 7, 5, 5, 6, 7, 20]);
      expect(old.toJson(), '[3,2,1,23,19,11,7,5,11,7,10,13,15,19,9,7,7,5,5,6,7,20]', reason: 'unused new parts are left off');
      expect(AvatarCfg.random(42).v, AvatarCfg.random(42).v);
      expect(pzColour(26, 0).a, 0, reason: 'no highlights');
    });

    test('every choice of every part draws', () async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      final base = AvatarCfg.random(7);
      for (var part = 0; part < AvatarCfg.fields.length; part++) {
        for (var i = 0; i < AvatarCfg.counts[part]; i++) {
          final w = PzAvatar(cfg: base.with_(part, i), size: 64);
          final painter = (w.build(_FakeContext()) as SizedBox).child as CustomPaint;
          painter.painter!.paint(canvas, const Size(64, 64));
        }
      }
      for (var i = 0; i < 20; i++) {
        final w = PzAvatar(cfg: AvatarCfg.shuffle(), size: 64);
        ((w.build(_FakeContext()) as SizedBox).child as CustomPaint).painter!.paint(canvas, const Size(64, 64));
      }
      rec.endRecording();
    });
  });

  group('camera', () {
    test('26 effects and 47 face lenses, each named once', () {
      expect(pzFx.length, 26);
      expect(pzFx.map((f) => f.mode).toSet().length, 26);
      expect(pzLenses.length, 47);
      expect(pzLenses.map((l) => l.name).toSet().length, 47);
    });

    test('every lens draws, on one face and on several', () {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      const f1 = PzFace(Rect.fromLTWH(0.2, 0.2, 0.3, 0.3), leftEye: Offset(0.3, 0.3), rightEye: Offset(0.4, 0.3), nose: Offset(0.35, 0.36), mouth: Offset(0.35, 0.42));
      const f2 = PzFace(Rect.fromLTWH(0.6, 0.5, 0.2, 0.2));
      for (var i = 0; i < pzLenses.length; i++) {
        PzLensPainter(lens: i, faces: const [f1, f2], map: PzLensPainter.fill).paint(canvas, const Size(400, 600));
      }
      rec.endRecording();
    });

    test('faces glide toward where they were found; a new face jumps', () {
      const a = PzFace(Rect.fromLTWH(0, 0, 100, 100), leftEye: Offset(30, 40));
      const b = PzFace(Rect.fromLTWH(10, 0, 100, 100), leftEye: Offset(40, 40));
      final s = smoothFaces([a], [b]);
      expect(s.single.box.left, 5);
      expect(s.single.leftEye, const Offset(35, 40));
      const far = PzFace(Rect.fromLTWH(500, 500, 100, 100));
      expect(smoothFaces([a], [far]).single.box.left, 500);
      expect(smoothFaces(const [], [b]).single.box.left, 10);
    });
  });
}

class _FakeContext extends Fake implements BuildContext {}
