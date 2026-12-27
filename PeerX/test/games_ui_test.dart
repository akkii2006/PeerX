// Every game's screen drawn on a small phone, with the most players it takes.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/core.dart';
import 'package:peerx/games/icons.dart';
import 'package:peerx/games/store.dart';
import 'package:peerx/games/ui.dart';
import 'package:peerx/games/quiz.dart';
import 'package:peerx/games/registry.dart';

Widget frame(Widget child) => MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(appBar: AppBar(title: const Text('Game')), body: SafeArea(child: child)),
    );

void main() {
  setUpAll(() => Countries.use(File('assets/games/countries.json').readAsStringSync()));

  for (final size in const [Size(320, 568), Size(430, 932), Size(1024, 768)]) {
    group('${size.width.toInt()}x${size.height.toInt()}', () {
      for (final g in gameList) {
        for (final players in {g.minPlayers, g.maxPlayers}) {
          if (g.create != null) {
            testWidgets('${g.id} turns, $players players', (t) async {
              t.view.physicalSize = size;
              t.view.devicePixelRatio = 1;
              addTearDown(t.view.reset);
              final names = [for (var i = 0; i < players; i++) 'A rather long name $i'];
              // Each place in turn, plus someone only watching.
              for (var me = -1; me < players; me++) {
                final state = g.create!(players, 7 + me);
                await t.pumpWidget(frame(KeyedSubtree(key: ValueKey(me), child: g.view!(GameCtx<GameState>(state, me, names, (_) {})))));
                await t.pump(const Duration(milliseconds: 100));
                expect(t.takeException(), isNull, reason: 'place $me');
              }
              await t.pumpWidget(const SizedBox());
              await t.pump(const Duration(seconds: 5));
            });
          }
          if (g.live != null) {
            testWidgets('${g.id} live, $players players', (t) async {
              t.view.physicalSize = size;
              t.view.devicePixelRatio = 1;
              addTearDown(t.view.reset);
              final names = [for (var i = 0; i < players; i++) 'A rather long name $i'];
              for (var me = 0; me < min(players, 2); me++) {
                final inbox = StreamController<(int, Map<String, dynamic>)>.broadcast();
                await t.pumpWidget(frame(KeyedSubtree(
                  key: ValueKey(me),
                  child: g.live!(RtCtx(me: me, players: players, seed: 5, names: names, send: (_) {}, inbox: inbox.stream, finish: (_) {})),
                )));
                for (var f = 0; f < 30; f++) {
                  await t.pump(const Duration(milliseconds: 33));
                }
                // A finger on the board does not break anything.
                await t.drag(find.byType(AspectRatio).first, const Offset(30, -30), warnIfMissed: false);
                await t.pump(const Duration(milliseconds: 100));
                expect(t.takeException(), isNull, reason: 'place $me');
                await t.pumpWidget(const SizedBox());
                await inbox.close();
              }
              await t.pump(const Duration(seconds: 5));
            });
          }
        }
      }
    });
  }

  testWidgets('the game lists fit a small phone', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final (group, solo) in [(true, false), (false, false), (false, true)]) {
      await t.pumpWidget(frame(GameList(key: UniqueKey(), isGroup: group, solo: solo, onPick: (_) {})));
      await t.drag(find.byType(ListView), const Offset(0, -3000));
      await t.pump();
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('cards for shared games fit', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(frame(const Center(child: GameResultView(result: GameResult('chess', 'Chess', 'A very long player name beat the computer at Chess', ['A', 'Computer'], 1, [0], [(0, {'f': 52, 't': 36})])))));
    expect(t.takeException(), isNull);
    await t.pumpWidget(frame(Center(child: Wrap(children: [for (final g in gameList) GameIcon(g.id, g.kind)]))));
    expect(t.takeException(), isNull);
  });
}
