// The game screen itself: against the computer, and two phones passing notes.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/app.dart';
import 'package:peerx/games/board.dart';
import 'package:peerx/games/chess.dart';
import 'package:peerx/games/quiz.dart';
import 'package:peerx/games/quiz_ui.dart';
import 'package:peerx/games/quizbook.dart';
import 'package:peerx/games/registry.dart';
import 'package:peerx/games/core.dart';
import 'package:peerx/games/rt.dart';
import 'dart:async';
import 'package:peerx/games/store.dart';
import 'package:peerx/games/ui.dart';

final sent = <(String, String)>[];
final hostSent = <(String, String)>[];

class Phone extends GameHost {
  @override
  final String me;
  Phone(this.me);
  @override
  Future<bool> send(String to, String text) async {
    (me == 'host' ? hostSent : sent).add((to, text));
    return true;
  }

  @override
  Future<Directory?> dir() async => null;
  @override
  Future<String> nameOf(String id) async => id;
}

/// Taps a square of an 8x8 board, counted from the top left.
Future<void> tapSquare(WidgetTester t, int x, int y) async {
  final box = t.getRect(find.byType(AspectRatio).first);
  final side = box.width - 16;
  await t.tapAt(Offset(box.left + 8 + (x + 0.5) * side / 8, box.center.dy - side / 2 + (y + 0.5) * side / 8));
  await t.pump();
}

void main() {
  setUp(() {
    sent.clear();
    Games.store = GameStore(Phone('me'), gamesById);
    Countries.use(File('assets/games/countries.json').readAsStringSync());
  });

  for (final game in botGames) {
    testWidgets('$game against the computer: it answers my move', (t) async {
      late GameMatch m;
      await t.runAsync(() async => m = await Games.store.createSolo(game, bot: 2));
      await t.pumpWidget(MaterialApp(home: MatchPage(match: m.id)));
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(() async {
        final s = m.state!;
        final move = switch (s) {
          Chess() => {'f': 52, 't': 36},
          LineGame() => {'x': 0, 'y': 0},
          Reversi r => {'a': List.generate(64, (i) => i).firstWhere((i) => r.flips(i, 0).isNotEmpty)},
          Checkers c => {'path': c.moves(0).first},
          _ => <String, Object>{},
        };
        expect(await Games.store.move(m, move), true);
        // The computer thinks on another thread.
        for (var i = 0; i < 100 && m.log.length < 2; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await t.pump(const Duration(milliseconds: 100));
      expect(m.log.length, greaterThanOrEqualTo(2), reason: game);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('chess with someone: the board opens and I can move at once', (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late GameCard card;
    await t.runAsync(() async => card = await Games.store.create('chess', 'sam', peer: 'sam'));
    final m = Games.store.matches[card.match]!;
    await t.pumpWidget(MaterialApp(home: MatchPage(match: m.id)));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    expect(find.textContaining('isn\'t here yet'), findsOneWidget);
    await tapSquare(t, 4, 6);
    await tapSquare(t, 4, 4);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    expect(m.log.length, 1, reason: 'white moved before black arrived');
    // Sam arrives, then leaves: the game waits.
    await t.runAsync(() => Games.store.receive('sam', '$gameNotePrefix{"m":"${m.id}","k":"here","t":${DateTime.now().millisecondsSinceEpoch}}'));
    await t.pump();
    expect(find.textContaining('isn\'t here yet'), findsNothing);
    await t.runAsync(() => Games.store.receive('sam', '$gameNotePrefix{"m":"${m.id}","k":"bye"}'));
    await t.pump();
    expect(find.textContaining('Paused'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the jetpack shooter runs against bots, and Leave ends it', (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late GameMatch m;
    await t.runAsync(() async => m = await Games.store.createSolo('jetpack', options: {'md': 2, 'mp': 3, 'mn': 3, 'bt': 5, 'lv': 2}));
    await t.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MatchPage(match: m.id))), child: const Text('open')))));
    await t.tap(find.text('open'));
    for (var f = 0; f < 240; f++) {
      await t.pump(const Duration(microseconds: 16667));
    }
    expect(find.textContaining('Us '), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Leave'));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Leave')));
    for (var f = 0; f < 30; f++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(m.status, 'done');
    expect(find.byType(MatchPage), findsNothing);
  });

  testWidgets('a quiz: written, taken, and the scores come back', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Games.quizzes = QuizBook(Phone('me'));
    quizName = (id) async => id;
    // Written in the editor.
    FriendQuiz? made;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(onPressed: () async => made = await Navigator.push<FriendQuiz>(context, MaterialPageRoute(builder: (_) => const QuizEditor())), child: const Text('open')))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send'));
    await t.pump();
    expect(find.text('Give the quiz a name'), findsOneWidget);
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'About me');
    await t.enterText(fields.at(1), 'My colour?');
    await t.enterText(fields.at(2), 'Red');
    await t.enterText(fields.at(3), 'Blue');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(made!.title, 'About me');
    expect(made!.asks.single.options, ['Red', 'Blue']);
    expect(FriendQuiz.parse(made!.encode())!.asks.single.right, 0);
    expect(t.takeException(), isNull);
    // Answers arrive from two people; only each one's first counts.
    await t.runAsync(() async {
      await Games.quizzes.receive('sam', '$quizNotePrefix{"i":"${made!.id}","a":[0]}');
      await Games.quizzes.receive('sam', '$quizNotePrefix{"i":"${made!.id}","a":[1]}');
      await Games.quizzes.receive('ada', '$quizNotePrefix{"i":"${made!.id}","a":[1]}');
      await Games.quizzes.receive('eve', '$quizNotePrefix{"i":"${made!.id}","a":[9]}');
      await Games.quizzes.receive('eve', '$quizNotePrefix junk');
    });
    expect(Games.quizzes.results[made!.id]!.keys, ['sam', 'ada']);
    expect(made!.score(Games.quizzes.results[made!.id]!['sam']!), 1);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: QuizCardView(quiz: made!, chat: 'sam', mine: true)))));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('0/1'), findsOneWidget);
    expect(t.takeException(), isNull);
    // Someone who hasn't taken it sees no scores.
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: QuizCardView(quiz: made!, chat: 'sam', mine: false)))));
    await t.pump();
    expect(find.text('Take it'), findsOneWidget);
    expect(find.text('1/1'), findsNothing);
    // Once taken it is one thin line with my score.
    await t.runAsync(() => Games.quizzes.answer(made!.id, [0], const []));
    await t.pump();
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('About me · 1/1'), findsOneWidget);
  });

  testWidgets('a card is full size only while its game is open', (t) async {
    late GameCard card;
    await t.runAsync(() async => card = await Games.store.create('chess', 'sam', peer: 'sam'));
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: GameCardView(card: card, chat: 'sam', from: 'me')))));
    await t.pump();
    expect(find.byType(FilledButton), findsOneWidget);
    final full = t.getSize(find.byType(GameCardView)).height;
    await t.runAsync(() => Games.store.quit(Games.store.matches[card.match]!));
    await t.pump();
    // Finished: one thin line, even though no newer game exists.
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Chess · Cancelled'), findsOneWidget);
    expect(t.getSize(find.byType(GameCardView)).height, lessThan(full / 3));
  });

  testWidgets('your own quiz is in the games list', (t) async {
    t.view.physicalSize = const Size(393, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var chosen = 0;
    for (final group in [true, false]) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: GameList(key: UniqueKey(), isGroup: group, solo: false, onPick: (_) {}, onQuiz: () => chosen++))));
      await t.tap(find.text('Your own quiz'));
    }
    expect(chosen, 2);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GameList(key: UniqueKey(), isGroup: false, solo: true, onPick: (_) {}, onQuiz: () {}))));
    expect(find.text('Your own quiz'), findsNothing);
  });

  testWidgets('a group lists only games for three or more', (t) async {
    t.view.physicalSize = const Size(393, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GameList(isGroup: true, solo: false, onPick: (_) {}))));
    for (final g in gameList) {
      expect(find.text(g.name), g.maxPlayers > 2 ? findsOneWidget : findsNothing, reason: g.name);
    }
    await t.pumpWidget(MaterialApp(home: Scaffold(body: GameList(key: UniqueKey(), isGroup: false, solo: false, onPick: (_) {}))));
    for (final g in gameList) {
      expect(find.text(g.name), g.minPlayers <= 2 ? findsOneWidget : findsNothing, reason: g.name);
    }
  });

  testWidgets('a thumb landing near the edge still drives the tank', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    TankBattle? sim;
    final inbox = StreamController<(int, Map<String, dynamic>)>.broadcast();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: RtView(ctx: RtCtx(me: 0, players: 2, seed: 1, names: const ['You', 'Sam'], send: (_) {}, inbox: inbox.stream, finish: (_) {}), make: (p, s) => sim = TankBattle(p, s)))));
    await t.pump(const Duration(milliseconds: 50));
    final start = sim!.pos[0].sublist(0, 2);
    final sticks = find.byType(FloatStick);
    expect(sticks, findsNWidgets(2));
    final area = t.getRect(sticks.first);
    // Down 6 px from the left edge, then push right and up.
    final g = await t.startGesture(Offset(area.left + 6, area.center.dy));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(12, -6));
      await t.pump(const Duration(milliseconds: 16));
    }
    for (var i = 0; i < 60; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    final moved = (sim!.pos[0][0] - start[0]).abs() + (sim!.pos[0][1] - start[1]).abs();
    expect(moved, greaterThan(0.05), reason: 'the tank moved');
    // The right stick aims.
    final aim = await t.startGesture(t.getRect(sticks.last).centerRight - const Offset(6, 0));
    await aim.moveBy(const Offset(-100, 0));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(sim!.pos[0][3], closeTo(3.14159, 0.3), reason: 'the gun turned left');
    await g.up();
    await aim.up();
    await t.pumpWidget(const SizedBox());
    await inbox.close();
  });

  testWidgets('someone who joined a group game can start it from its screen', (t) async {
    // The host's phone, answering by itself.
    final hostStore = GameStore(Phone('host'), gamesById);
    late GameCard card;
    await t.runAsync(() async => card = await hostStore.create('ludo', 'group'));
    sent.clear();
    Games.store = GameStore(Phone('me'), gamesById);
    final m = Games.store.invite(card, 'group', 'host')!;
    await t.runAsync(() => Games.ready());
    await t.pumpWidget(MaterialApp(home: MatchPage(match: m.id)));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    // My join reaches the host, whose answer reaches me.
    Future<void> pass() async {
      for (var round = 0; round < 4; round++) {
        final out = [...sent];
        sent.clear();
        for (final (to, text) in out) {
          if (!text.startsWith(gameNotePrefix)) continue;
          if (to == 'host') {
            final before = hostSent.length;
            await hostStore.receive('me', text);
            for (final x in hostSent.sublist(before)) {
              if (x.$1 == 'me') await Games.store.receive('host', x.$2);
            }
          }
        }
      }
    }

    await t.runAsync(pass);
    await t.pump();
    expect(m.players, ['host', 'me']);
    expect(find.text('Start'), findsOneWidget);
    await t.tap(find.text('Start'));
    await t.runAsync(pass);
    await t.pump();
    expect(hostStore.matches[card.match]!.status, 'play');
    expect(m.status, 'play');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a finished game offers share and another go', (t) async {
    late GameMatch m;
    await t.runAsync(() async => m = await Games.store.createSolo('archery'));
    await t.runAsync(() async {
      while (m.status == 'play') {
        await Games.store.move(m, {'s': 7, 'x': 0.0, 'y': 0.0});
      }
    });
    await t.pumpWidget(MaterialApp(home: MatchPage(match: m.id)));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Play again'), findsOneWidget);
    expect(find.textContaining('You: 42'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
