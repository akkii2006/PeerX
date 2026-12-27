// Build 76: reminders and checklists in my own chat, voice message
// transcripts, and location (places, spots and live). Driven by taps, the way
// a person uses them.
import 'dart:async';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull, Composer;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/core/attachments/attachment.dart';
import 'package:peerx/core/audio/transcribe.dart';
import 'package:peerx/core/calls/fake_calls.dart';
import 'package:peerx/core/settings/app_prefs.dart';
import 'package:peerx/features/location/location_settings.dart';
import 'package:peerx/core/crypto/local_crypt.dart';
import 'package:peerx/core/identity/identity_service.dart';
import 'package:peerx/core/location/live_location.dart';
import 'package:peerx/core/location/location_card.dart';
import 'package:peerx/core/messages/reply.dart';
import 'package:peerx/core/notes/notes.dart';
import 'package:peerx/core/relay/relay_service.dart';
import 'package:peerx/core/settings/settings_service.dart';
import 'package:peerx/data/db/database.dart';
import 'package:peerx/design/theme.dart';
import 'package:peerx/features/chat/notes_ui.dart';
import 'package:peerx/features/chat/parts/attachments.dart';
import 'package:peerx/features/chat/parts/composer.dart';
import 'package:peerx/features/location/apple_map.dart';
import 'package:peerx/features/location/location_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

const me = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const alice = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const bob = 'cccccccccccccccccccccccccccccccc';
const key = 'zo060cy2M+x7cMF4FKXHbs0CloUFDTRHRboFhw5YfVk=';
const gid = 'group-0001';

late AppDatabase db;
final alerts = <int, DateTime>{};
final nativeCalls = <(String, Object?)>[];
final pendingStops = <String>[];

Widget app(Widget home) => MaterialApp(theme: buildPxTheme(Brightness.light, Colors.blue), home: home);

Future<void> addMsg(String id, String conv, String from, String text) => db.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(conv),
      fromId: Value(from),
      ciphertext: const Value(''),
      plaintext: Value(text),
      sentAt: Value(DateTime.now().millisecondsSinceEpoch),
      delivered: const Value(true),
      read: const Value(true),
      messageId: Value(id),
      isQueued: const Value(false),
    ));

Future<String?> textOf(String id) async => (await db.messagesDao.getByMessageId(id))?.plaintext;

/// Shows whatever is in my own chat, newest first, the way the chat does.
class _MyNotes extends StatelessWidget {
  const _MyNotes();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: StreamBuilder<List<Message>>(
          stream: database.messagesDao.watchRecent(me, 50),
          builder: (context, snap) => ListView(children: [
            for (final m in snap.data ?? const <Message>[])
              if (Note.parse(m.plaintext) case final n?) NoteCard(message: m, note: n),
          ]),
        ),
      );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService().init();
    LocalCrypt.useKeyForTesting(SecretKey(List.filled(32, 9)));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    useDatabaseForTesting(db);
    IdentityService().useForTesting(deviceId: me, publicKey: key);
    alerts.clear();
    Notes.setAlert = ({required int id, required String title, required String body, required DateTime at, required String messageId}) async => alerts[id] = at;
    Notes.cancelAlert = (id) async => alerts.remove(id);
    AppleMap.enabled = false;
    AttachmentInfo.folder = '/tmp';
    nativeCalls.clear();
    LiveLocation.native = (m, [a]) async {
      nativeCalls.add((m, a));
      return m == 'takeStops' ? pendingStops.toList() : null;
    };
    pendingStops.clear();
    LiveLocation.chatName = (chat) async => chat == gid ? 'Trip' : 'Alice';
    LiveLocation.battery = () async => 100;
    AppPrefs.instance.load();
    LiveLocation.instance.resetForTests();
  });
  tearDown(() => db.close());

  // ── Reminders and checklists ──────────────────────────────────────────────

  group('notes', () {
    test('a reminder and a checklist survive being stored', () {
      final r = Note(kind: 'r', title: 'Call mom', at: 1800000000000);
      final back = Note.parse(r.encode())!;
      expect(back.isReminder, true);
      expect(back.title, 'Call mom');
      expect(back.at, 1800000000000);
      expect(back.pending, true);
      final c = Note(kind: 'c', title: 'Groceries', items: const [NoteItem('Milk', done: true), NoteItem('Eggs')]);
      final c2 = Note.parse(c.encode())!;
      expect(c2.items.map((i) => i.text), ['Milk', 'Eggs']);
      expect(c2.ticked, 1);
      expect(c2.finished, false);
      expect(c2.copy(items: [for (final i in c2.items) NoteItem(i.text, done: true)]).finished, true);
      expect(messagePreview(r.encode()), '⏰ Call mom');
      expect(messagePreview(c.encode()), '☑︎ Groceries');
      expect(Note.parse('hello'), isNull);
    });

    test('quick times: tonight only while there is time before it', () {
      final morning = quickTimes(DateTime(2026, 12, 17, 10, 0));
      expect(morning.map((e) => e.$1), ['In 1 hour', 'Tonight', 'Tomorrow']);
      expect(morning[1].$2, DateTime(2026, 12, 17, 20));
      expect(morning[2].$2, DateTime(2026, 12, 18, 9));
      final late = quickTimes(DateTime(2026, 12, 17, 19, 45));
      expect(late.map((e) => e.$1), ['In 1 hour', 'Tomorrow']);
    });

    testWidgets('setting a reminder from the sheet saves it and sets the alert', (tester) async {
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => showReminderSheet(context, initialText: 'Call mom'), child: const Text('open')))),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Call mom'), findsOneWidget);
      await tester.tap(find.text('Tomorrow'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('reminder-save')));
      await tester.pumpAndSettle();
      final all = await tester.runAsync(Notes.all);
      expect(all!.length, 1);
      final (m, n) = all.first;
      expect(m.conversationId, me);
      expect(n.title, 'Call mom');
      final now = DateTime.now();
      expect(n.when, DateTime(now.year, now.month, now.day + 1, 9));
      expect(alerts[Notes.alertId(m.messageId)], n.when);
    });

    testWidgets('several reminders each get their own alert, and done ones lose theirs', (tester) async {
      final soon = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch;
      final ids = await tester.runAsync(() async => [
            await Notes.add(Note(kind: 'r', title: 'One', at: soon)),
            await Notes.add(Note(kind: 'r', title: 'Two', at: soon + 60000)),
            await Notes.add(Note(kind: 'r', title: 'Three', at: soon + 120000)),
          ]);
      expect(alerts.length, 3);
      await tester.pumpWidget(app(const _MyNotes()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Two'), findsOneWidget);
      // Tick "Two" done right on the card.
      await tester.tap(find.byKey(ValueKey('note-done-${ids![1]}')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(Note.parse(await tester.runAsync<String?>(() => textOf(ids[1])))!.done, true);
      expect(alerts.containsKey(Notes.alertId(ids[1])), false);
      expect(alerts.length, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('making a checklist and ticking items off in the chat', (tester) async {
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => openChecklist(context, initialTitle: 'Groceries'), child: const Text('open')))),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('checklist-item-0')), 'Milk');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('checklist-item-1')), 'Eggs');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('checklist-save')));
      await tester.pumpAndSettle();
      final all = await tester.runAsync(Notes.all);
      expect(all!.length, 1);
      final (m, n) = all.first;
      expect(n.isChecklist, true);
      expect(n.title, 'Groceries');
      expect(n.items.map((i) => i.text), ['Milk', 'Eggs']);
      expect(alerts, isEmpty); // no reminder asked for

      await tester.pumpWidget(app(const _MyNotes()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('0 of 2'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('note-item-${m.messageId}-1')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('1 of 2'), findsOneWidget);
      expect(Note.parse(await tester.runAsync<String?>(() => textOf(m.messageId)))!.items[1].done, true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });

    test('at start, alerts are set again for reminders still to come', () async {
      final soon = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
      final id = await Notes.add(Note(kind: 'r', title: 'Later', at: soon));
      await Notes.add(Note(kind: 'r', title: 'Past', at: DateTime.now().subtract(const Duration(hours: 1)).millisecondsSinceEpoch));
      alerts.clear(); // as if an update had dropped them
      await Notes.sync();
      expect(alerts.keys, [Notes.alertId(id)]);
    });

    testWidgets('the text box in my own chat has the two buttons', (tester) async {
      var reminder = 0, checklist = 0;
      final text = TextEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(app(Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: Composer(
            controller: text,
            focusNode: focus,
            onSend: () {},
            onAttach: () {},
            onStartRecording: () async => false,
            onFinishRecording: () {},
            onCancelRecording: () {},
            recording: false,
            fieldActions: [
              ComposerAction(CupertinoIcons.bell, 'Reminder', () => reminder++),
              ComposerAction(CupertinoIcons.checkmark_square, 'Checklist', () => checklist++),
            ],
          ),
        ),
      )));
      await tester.tap(find.byKey(const ValueKey('composer-Reminder')));
      await tester.tap(find.byKey(const ValueKey('composer-Checklist')));
      expect((reminder, checklist), (1, 1));
    });
  });

  // ── Voice message transcripts ─────────────────────────────────────────────

  group('transcripts', () {
    Future<AttachmentInfo> voice(String id) async {
      final info = AttachmentInfo(kind: 'audio', name: 'voice_1.m4a', mime: 'audio/mp4', size: 10, path: '/tmp/voice_1.m4a', durationMs: 4000);
      await addMsg(id, alice, alice, info.toRef());
      return info;
    }

    testWidgets('tap Transcribe: the words show and are kept with the message', (tester) async {
      final info = (await tester.runAsync(() => voice('v1')))!;
      String? asked;
      Transcriber.run = (path, lang) async {
        asked = path;
        return 'See you at the station at six';
      };
      await tester.pumpWidget(app(Scaffold(body: Center(child: VoiceContent(info: info, seed: 'v1', foreground: Colors.black, messageId: 'v1')))));
      await tester.tap(find.byKey(const ValueKey('transcribe-v1')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(asked, '/tmp/voice_1.m4a');
      expect(find.text('See you at the station at six'), findsOneWidget);
      final saved = AttachmentInfo.fromRef(await tester.runAsync<String?>(() => textOf('v1')));
      expect(saved!.transcript, 'See you at the station at six');
      expect(saved.path, info.path);
      // Shown straight away next time, without asking again.
      asked = null;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pumpWidget(app(Scaffold(body: Center(child: VoiceContent(info: saved, seed: 'v1', foreground: Colors.black, messageId: 'v1')))));
      expect(find.text('See you at the station at six'), findsOneWidget);
      expect(asked, isNull);
    });

    testWidgets('a phone that cannot do it says so', (tester) async {
      final info = (await tester.runAsync(() => voice('v2')))!;
      Transcriber.run = (path, lang) async => throw PlatformException(code: 'unavailable');
      await tester.pumpWidget(app(Scaffold(body: Center(child: VoiceContent(info: info, seed: 'v2', foreground: Colors.black, messageId: 'v2')))));
      await tester.tap(find.byKey(const ValueKey('transcribe-v2')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(find.text('Not available on this phone'), findsOneWidget);
      expect(AttachmentInfo.fromRef(await tester.runAsync<String?>(() => textOf('v2')))!.transcript, '');
    });
  });

  // ── Location ──────────────────────────────────────────────────────────────

  group('location', () {
    final relay = RelayService();
    final sentCards = <(String, String, String)>[];
    final live = <(String, String)>[];
    late StreamController<LivePos> moves;

    setUp(() async {
      sentCards.clear();
      live.clear();
      moves = StreamController<LivePos>.broadcast();
      LiveLocation.allow = () async => null;
      LiveLocation.here = () async => LivePos(12.9716, 77.5946, DateTime.now().millisecondsSinceEpoch);
      LiveLocation.track = () => moves.stream;
      LiveLocation.sendLive = (peer, text) async {
        live.add((peer, text));
        return true;
      };
      LiveLocation.sendText = (chat, text, id) async {
        sentCards.add((chat, text, id));
        await addMsg(id, chat, me, text);
        return null;
      };
      await db.contactsDao.upsertContact(ContactsCompanion.insert(deviceId: alice, publicKey: key, createdAt: 1, nickname: const Value('Alice')));
    });
    tearDown(() => moves.close());

    test('cards survive being stored and read badly made ones as nothing', () {
      final c = LocationCard(live: false, lat: 12.97161234, lon: 77.59461234, name: 'Toit', address: '100 Feet Rd', at: 5);
      final b = LocationCard.parse(c.encode())!;
      expect((b.lat, b.lon, b.name, b.address, b.live), (12.971612, 77.594612, 'Toit', '100 Feet Rd', false));
      expect(messagePreview(c.encode()), '📍 Toit');
      expect(LocationCard.parse('${locationPrefix}{"a":95,"o":1}'), isNull);
      final l = LocationCard(live: true, lat: 1, lon: 2, until: 1000);
      expect(l.activeAt(999), true);
      expect(l.activeAt(1000), false);
      expect(LocationCard(live: true, lat: 1, lon: 2).activeAt(1 << 50), true); // until I stop
    });

    test('a live location from the card\'s sender moves it; anyone else is ignored', () async {
      await addMsg('L1', alice, alice, LocationCard(live: true, lat: 10, lon: 20, at: 1).encode());
      final card = LocationCard.parse(await textOf('L1'))!;
      await relay.debugReceiveControl(alice, '$locationNotePrefix{"m":"L1","a":10.5,"o":20.5,"t":${DateTime.now().millisecondsSinceEpoch}}');
      expect(LiveLocation.instance.positionOf('L1', card).lat, 10.5);
      await relay.debugReceiveControl(bob, '$locationNotePrefix{"m":"L1","a":50,"o":50,"t":${DateTime.now().millisecondsSinceEpoch}}');
      expect(LiveLocation.instance.positionOf('L1', card).lat, 10.5);
      expect(LiveLocation.instance.isActive('L1', card), true);
      await relay.debugReceiveControl(alice, '$locationNotePrefix{"m":"L1","s":1}');
      expect(LiveLocation.instance.isActive('L1', card), false);
    });

    test('sharing live in a group: updates go to everyone, and stopping ends the card', () async {
      await db.groupsDao.upsertGroup(GroupsCompanion.insert(id: gid, name: 'Trip', ownerId: me, createdAt: 1));
      await db.groupsDao.replaceMembers(gid, [
        for (final id in [me, alice, bob]) GroupMembersCompanion.insert(groupId: gid, deviceId: id, publicKey: key),
      ]);
      expect(await LiveLocation.instance.share(gid, const Duration(hours: 1)), isNull);
      expect(sentCards.length, 1);
      final id = sentCards.first.$3;
      final card = LocationCard.parse(sentCards.first.$2)!;
      expect(card.live, true);
      expect(card.until, greaterThan(DateTime.now().millisecondsSinceEpoch));
      expect(LiveLocation.instance.sharingIn, {gid});

      // Moving far enough sends a position to both, but not to me.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      LiveLocation.instance.debugBackdate(id);
      moves.add(LivePos(12.99, 77.60, DateTime.now().millisecondsSinceEpoch));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect({for (final (p, _) in live) p}, {alice, bob});
      expect(live.every((e) => e.$2.startsWith(locationNotePrefix) && e.$2.contains('"m":"$id"')), true);

      // Standing still: the 30-second update says "still here, as of now",
      // not the time of the last move.
      live.clear();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final before = DateTime.now().millisecondsSinceEpoch;
      LiveLocation.instance.debugBackdate(id);
      await LiveLocation.instance.debugBeat();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(live.length, 2);
      final t = int.parse(RegExp(r'"t":(\d+)').firstMatch(live.first.$2)!.group(1)!);
      expect(t, greaterThanOrEqualTo(before));
      expect(LiveLocation.instance.positionOf(id, card).at, greaterThanOrEqualTo(before));

      live.clear();
      await LiveLocation.instance.stop(id);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final ended = LocationCard.parse(await textOf(id))!;
      expect(ended.stopped, true);
      expect(ended.lat, closeTo(12.99, 1e-6));
      expect(live.any((e) => e.$2.contains('"s":1')), true);
      expect(LiveLocation.instance.sharingIn, isEmpty);
    });

    test('a share that ran out while the app was closed ends at start', () async {
      await SettingsService().putString('live_loc_v1', '[{"m":"OLD","c":"$me","u":${DateTime.now().millisecondsSinceEpoch - 1000}}]');
      await addMsg('OLD', me, me, LocationCard(live: true, lat: 1, lon: 2, until: DateTime.now().millisecondsSinceEpoch - 1000).encode());
      LiveLocation.instance.debugForgetLoaded();
      await LiveLocation.instance.resume();
      expect(LocationCard.parse(await textOf('OLD'))!.stopped, true);
      expect(LiveLocation.instance.sharingIn, isEmpty);
    });

    testWidgets('the picker sends where I am, and starts a live share until I stop', (tester) async {
      Future<void> open() async {
        await tester.pumpWidget(app(Builder(
          builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => openLocationPicker(context, alice, allowLive: true), child: const Text('open')))),
        )));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }

      await open();
      await tester.tap(find.byKey(const ValueKey('send-here')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(sentCards.length, 1);
      final pin = LocationCard.parse(sentCards.first.$2)!;
      expect((pin.live, pin.lat, pin.lon), (false, 12.9716, 77.5946));
      expect(find.text('open'), findsOneWidget); // the picker closed

      await open();
      await tester.tap(find.byKey(const ValueKey('share-live')));
      await tester.pumpAndSettle();
      expect(find.text('Until I stop'), findsOneWidget);
      expect(find.text('15 minutes'), findsOneWidget);
      await tester.tap(find.text('Until I stop'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(sentCards.length, 2);
      final liveCard = LocationCard.parse(sentCards[1].$2)!;
      expect((liveCard.live, liveCard.until), (true, 0));
      expect(LiveLocation.instance.sharingIn, {alice});
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
      LiveLocation.instance.resetForTests();
    });

    testWidgets('my own chat has no live sharing, only places', (tester) async {
      await tester.pumpWidget(app(const LocationPickerPage(chat: me, allowLive: false)));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(find.byKey(const ValueKey('share-live')), findsNothing);
      expect(find.byKey(const ValueKey('send-here')), findsOneWidget);
    });

    testWidgets('a live card shows Stop to its sender, and Stop ends it', (tester) async {
      await tester.runAsync(() => LiveLocation.instance.share(me, null));
      final id = sentCards.isEmpty ? (await tester.runAsync(() => db.messagesDao.recentForBrowsing(me)))!.last.messageId : sentCards.first.$3;
      final m = (await tester.runAsync(() => db.messagesDao.getByMessageId(id)))!;
      final card = LocationCard.parse(m.plaintext)!;
      await tester.pumpWidget(app(Scaffold(body: Center(child: LocationCardView(message: m, card: card, mine: true, onOpen: () {})))));
      expect(find.text('Live location'), findsOneWidget);
      expect(find.textContaining('Updated'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('stop-live-$id')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.byKey(ValueKey('stop-live-$id')), findsNothing);
      expect(LocationCard.parse(await tester.runAsync<String?>(() => textOf(id)))!.stopped, true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('someone else\'s place shows its name and address, with no Stop', (tester) async {
      final card = LocationCard(live: false, lat: 1, lon: 2, name: 'Toit', address: '100 Feet Rd, Indiranagar');
      await tester.runAsync(() => addMsg('P1', alice, alice, card.encode()));
      final m = (await tester.runAsync(() => db.messagesDao.getByMessageId('P1')))!;
      var opened = 0;
      await tester.pumpWidget(app(Scaffold(body: Center(child: LocationCardView(message: m, card: card, mine: false, onOpen: () => opened++)))));
      expect(find.text('Toit'), findsOneWidget);
      expect(find.text('100 Feet Rd, Indiranagar'), findsOneWidget);
      expect(find.text('Stop'), findsNothing);
      await tester.tap(find.text('Toit'));
      expect(opened, 1);
    });
  });

  // ── More location: settings, refresh, Lock Screen ─────────────────────────

  group('location settings', () {
    final relay = RelayService();
    final live = <(String, String)>[];
    late StreamController<LivePos> moves;
    var pos = LivePos(12.97161, 77.59461, 0);

    setUp(() async {
      live.clear();
      moves = StreamController<LivePos>.broadcast();
      pos = LivePos(12.97161, 77.59461, DateTime.now().millisecondsSinceEpoch);
      LiveLocation.allow = () async => null;
      LiveLocation.here = () async => pos;
      LiveLocation.track = () => moves.stream;
      LiveLocation.sendLive = (peer, text) async {
        live.add((peer, text));
        return true;
      };
      LiveLocation.sendText = (chat, text, id) async {
        await addMsg(id, chat, me, text);
        return null;
      };
      await db.groupsDao.upsertGroup(GroupsCompanion.insert(id: gid, name: 'Trip', ownerId: me, createdAt: 1));
      await db.groupsDao.replaceMembers(gid, [
        for (final id in [me, alice, bob]) GroupMembersCompanion.insert(groupId: gid, deviceId: id, publicKey: key),
      ]);
    });
    tearDown(() async {
      LiveLocation.instance.resetForTests();
      await moves.close();
    });

    Future<String> start([Duration? d = const Duration(hours: 1)]) async {
      expect(await LiveLocation.instance.share(gid, d), isNull);
      return LiveLocation.instance.mySessionIn(gid)!;
    }

    test('precise off rounds my position to about 1 km, in the card and in updates', () async {
      AppPrefs.instance.set('locPrecise', false);
      final id = await start();
      final card = LocationCard.parse(await textOf(id))!;
      expect((card.lat, card.lon), (12.97, 77.59));
      LiveLocation.instance.debugBackdate(id);
      await LiveLocation.instance.debugBeat();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(live.first.$2.contains('"a":12.97,"o":77.59'), true);
      AppPrefs.instance.set('locPrecise', true);
    });

    test('a refresh from someone in the chat gets a fresh spot, once every 30 seconds', () async {
      final id = await start();
      live.clear();
      pos = LivePos(13.0, 77.6, DateTime.now().millisecondsSinceEpoch);
      await relay.debugReceiveControl(alice, '$locationNotePrefix{"m":"$id","r":1}');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect({for (final (p, _) in live) p}, {alice, bob});
      expect(live.first.$2.contains('"a":13.0'), true);
      live.clear();
      await relay.debugReceiveControl(alice, '$locationNotePrefix{"m":"$id","r":1}');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(live, isEmpty); // too soon
      await relay.debugReceiveControl('eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee', '$locationNotePrefix{"m":"$id","r":1}');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(live, isEmpty); // not in the chat
    });

    test('refresh turned off: no answer', () async {
      AppPrefs.instance.set('locRefresh', false);
      final id = await start();
      live.clear();
      await relay.debugReceiveControl(bob, '$locationNotePrefix{"m":"$id","r":1}');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(live, isEmpty);
      AppPrefs.instance.set('locRefresh', true);
    });

    test('asking for a refresh goes only to the sharer, at most every 30 seconds', () async {
      await addMsg('THEIRS', gid, alice, LocationCard(live: true, lat: 1, lon: 2).encode());
      final m = (await db.messagesDao.getByMessageId('THEIRS'))!;
      expect(await LiveLocation.instance.askRefresh(m), true);
      expect(live.single.$1, alice);
      expect(live.single.$2.contains('"r":1'), true);
      expect(await LiveLocation.instance.askRefresh(m), false);
      expect(LiveLocation.instance.canAskRefresh('THEIRS'), false);
    });

    test('low battery holds updates', () async {
      AppPrefs.instance.set('locBattery', 20.0);
      LiveLocation.battery = () async => 10;
      final id = await start();
      live.clear();
      LiveLocation.instance.debugBackdate(id);
      await LiveLocation.instance.debugBeat();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(live, isEmpty);
      AppPrefs.instance.set('locBattery', 0.0);
    });

    test('"Until I stop" never ends by itself unless a limit is set', () async {
      final id = await start(null);
      LiveLocation.instance.debugStartedAgo(id, const Duration(hours: 100));
      await LiveLocation.instance.debugBeat();
      expect(LiveLocation.instance.isMine(id), true);
      AppPrefs.instance.set('locMaxHours', 24.0);
      await LiveLocation.instance.debugBeat();
      expect(LiveLocation.instance.isMine(id), false);
      expect(LocationCard.parse(await textOf(id))!.stopped, true);
      AppPrefs.instance.set('locMaxHours', 0.0);
    });

    test('the Lock Screen shows my share and someone else\'s, and goes when they end', () async {
      final id = await start();
      expect(nativeCalls.any((c) => c.$1 == 'liveStart' && (c.$2 as Map)['kind'] == 'share' && (c.$2 as Map)['name'] == 'Trip'), true);
      expect(nativeCalls.any((c) => c.$1 == 'keepAlive' && (c.$2 as Map)['on'] == true), true);
      await LiveLocation.instance.stop(id);
      expect(nativeCalls.any((c) => c.$1 == 'liveEnd' && (c.$2 as Map)['id'] == id), true);
      expect(nativeCalls.last.$1 == 'keepAlive' || nativeCalls.any((c) => c.$1 == 'keepAlive' && (c.$2 as Map)['on'] == false), true);

      final theirs = LocationCard(live: true, lat: 1, lon: 2, until: DateTime.now().millisecondsSinceEpoch + 60000).encode();
      await addMsg('T2', gid, alice, theirs);
      nativeCalls.clear();
      await LiveLocation.instance.cardArrived(gid, alice, 'T2', theirs);
      expect(nativeCalls.single.$1, 'liveStart');
      expect((nativeCalls.single.$2 as Map)['kind'], 'view');
      await relay.debugReceiveControl(alice, '$locationNotePrefix{"m":"T2","s":1}');
      expect(nativeCalls.last.$1, 'liveEnd');
    });

    test('Stop from the Lock Screen or the notification ends the share at start', () async {
      final id = await start();
      pendingStops.add('all');
      await LiveLocation.instance.resume();
      expect(LiveLocation.instance.isMine(id), false);
      expect(LocationCard.parse(await textOf(id))!.stopped, true);
    });

    test('woken after a swipe-away: a fresh spot goes out', () async {
      final id = await start();
      live.clear();
      pos = LivePos(13.5, 78.0, DateTime.now().millisecondsSinceEpoch);
      await LiveLocation.instance.woke();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(live.length, 2);
      expect(live.first.$2.contains('"a":13.5'), true);
      expect(LiveLocation.instance.isMine(id), true);
    });

    testWidgets('the Location settings page: switches and sliders work', (tester) async {
      tester.view.physicalSize = const Size(750, 3200);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const LocationSettingsPage()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('Keep sharing after closing PeerX'), findsOneWidget);
      expect(find.text('Never'), findsOneWidget); // "Until I stop" has no limit by default
      expect(AppPrefs.instance.b('locPrecise'), true);
      await tester.tap(find.text('Precise location'));
      await tester.pump();
      // The switch row toggles when its switch is tapped.
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('loc-locPrecise')), matching: find.byType(CupertinoSwitch)));
      await tester.pump();
      expect(AppPrefs.instance.b('locPrecise'), false);
      AppPrefs.instance.set('locPrecise', true);
      await tester.tap(find.byKey(const ValueKey('loc-locDefaultLen')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('8 hours').last);
      await tester.pumpAndSettle();
      expect(AppPrefs.instance.i('locDefaultLen'), 2);
      AppPrefs.instance.set('locDefaultLen', 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });

  // ── Call me ───────────────────────────────────────────────────────────────

  group('call me', () {
    final asked = <(String, int)>[];
    final rang = <(String, String)>[];
    final cancelled = <String>[];

    setUp(() {
      asked.clear();
      rang.clear();
      cancelled.clear();
      FakeCalls.toServer = (id, at) async {
        asked.add((id, at));
        return null;
      };
      FakeCalls.cancelOnServer = (id) async {
        cancelled.add(id);
        return null;
      };
      FakeCalls.ring = ({required callId, required name}) async => rang.add((callId, name));
    });

    test('set up, ring when the note arrives, and the card says it called', () async {
      final at = DateTime.now().add(const Duration(minutes: 2));
      expect(await FakeCalls.schedule('', at), isNull);
      final (id, whenAt) = asked.single;
      expect(whenAt, at.millisecondsSinceEpoch);
      expect(FakeCalls.isFake(id), true);
      expect(FakeCalls.nameOf(id), 'PeerX'); // the default name
      final n = Note.parse(await textOf(id))!;
      expect((n.isCall, n.title, n.finished), (true, 'PeerX', false));
      expect(alerts, isEmpty); // the server rings, not a local alert
      expect(messagePreview(n.encode()), '📞 Call from PeerX');
      await FakeCalls.arrived('$fakeCallPrefix{"i":"$id"}');
      expect(rang.single, (id, 'PeerX'));
      expect(Note.parse(await textOf(id))!.done, true);
    });

    test('a note for a call this phone never set up does nothing', () async {
      await FakeCalls.arrived('$fakeCallPrefix{"i":"not-mine"}');
      expect(rang, isEmpty);
    });

    test('too soon is refused; cancelling calls it off on the server', () async {
      expect(await FakeCalls.schedule('Mom', DateTime.now().add(const Duration(seconds: 2))), isNotNull);
      expect(await FakeCalls.schedule('Mom', DateTime.now().add(const Duration(hours: 1))), isNull);
      final id = asked.single.$1;
      expect(await FakeCalls.cancel(id), isNull);
      expect(cancelled, [id]);
      expect(Note.parse(await textOf(id))!.done, true);
    });

    test('Android, rung by a push with PeerX closed', () async {
      await FakeCalls.schedule('Boss', DateTime.now().add(const Duration(minutes: 5)));
      final id = asked.single.$1;
      expect(await FakeCalls.fromPush({'ring': '1', 'callId': id.toUpperCase()}), true);
      expect(rang.single, (id, 'Boss'));
      expect(await FakeCalls.fromPush({'ring': '1', 'callId': 'someone-else'}), false);
    });

    testWidgets('the sheet: pick 2 minutes, a name, and it is set up', (tester) async {
      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => showCallMeSheet(context), child: const Text('open')))),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('callme-name'))).controller!.text, 'PeerX');
      await tester.enterText(find.byKey(const ValueKey('callme-name')), 'Mom');
      await tester.tap(find.byKey(const ValueKey('callme-In 2 min')));
      await tester.pump();
      expect(find.text('Call me in 2 minutes'), findsOneWidget);
      final before = DateTime.now().millisecondsSinceEpoch;
      await tester.tap(find.byKey(const ValueKey('callme-go')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(asked.length, 1);
      expect(asked.single.$2 - before, closeTo(120000, 3000));
      expect(FakeCalls.nameOf(asked.single.$1), 'Mom');
      expect(find.text('open'), findsOneWidget);
    });
  });

  test('reminders, checklists and Call me are a beta on Android only', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    AppPrefs.instance.set('notesBeta', false);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(Notes.available, true);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(Notes.available, false);
    AppPrefs.instance.set('notesBeta', true);
    expect(Notes.available, true);
    AppPrefs.instance.set('notesBeta', false);
  });
}
