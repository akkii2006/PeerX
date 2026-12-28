import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/core.dart';
import 'package:peerx/games/poker/poker.dart';
import 'package:peerx/games/poker/poker_crypto.dart';
import 'package:peerx/games/poker/poker_driver.dart';
import 'package:peerx/games/poker/poker_play.dart';
import 'package:peerx/games/poker/poker_view.dart';

/// A table brought to the flop, every seat's part done here.
Poker tableAtFlop(int seats) {
  final g = Poker(1, 7)..configure({'bt': seats - 1, 'ch': 1000, 'rm': 0, 'tm': 30});
  final sec = <int, HandSecrets>{};
  HandSecrets s(int x) => sec.putIfAbsent(x, HandSecrets.fresh);
  bool mv(int x, Map<String, dynamic> m) => g.apply(g.isBot(x) ? 0 : x, {...m, if (g.isBot(x)) 's': x});
  mv(0, {'k': 'hand', 'h': 1, 't': 1000});
  while (g.cryptoSeat >= 0) {
    final c = g.cryptoSeat;
    mv(c, {'k': g.phase == Phase.shuffle ? 'shuf' : 'lock', 'h': 1, 'd': g.phase == Phase.shuffle ? shuffleStep(g.deck, s(c).global) : lockStep(g.deck, s(c).global, s(c).cards)});
  }
  for (final x in g.inHand) {
    final k = owedKeys(g, x, s(x));
    if (k != null) mv(x, k);
  }
  // Everyone calls to the flop.
  while (g.phase == Phase.play && g.street == 0) {
    final t = g.toAct;
    final need = g.currentBet - (g.committed[t] ?? 0);
    mv(t, {'k': 'act', 'h': 1, 'a': need == 0 ? 'check' : 'call'});
  }
  for (final x in g.inHand) {
    final k = owedKeys(g, x, s(x));
    if (k != null) mv(x, k);
  }
  return g;
}

void main() {
  for (final seats in [2, 6, 8]) {
    for (final size in [const Size(375, 667), const Size(430, 932)]) {
      for (final dark in [false, true]) {
        testWidgets('the table: $seats seats, ${size.width.toInt()} wide, ${dark ? 'dark' : 'light'}', (t) async {
          final g = tableAtFlop(seats);
          expect(g.board.length, 3, reason: 'the flop is out');
          t.view.physicalSize = size * 3;
          t.view.devicePixelRatio = 3;
          addTearDown(t.view.resetPhysicalSize);
          await t.pumpWidget(MaterialApp(
            theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
            home: Scaffold(body: PokerView(GameCtx<GameState>(g, 0, const ['Akhil'], (_) {}))),
          ));
          await t.pump(const Duration(milliseconds: 400));
          expect(t.takeException(), isNull, reason: 'no overflow or error');
          expect(find.text('Pot ${g.pot}'), findsOneWidget);
          // My own chips are fully on screen, above the action bar.
          final mine = find.text('${g.seats[0].chips}');
          expect(mine, findsWidgets);
          final r = t.getRect(mine.first);
          final bar = t.getRect(find.byKey(const ValueKey('poker-emoji')));
          expect(r.bottom, lessThanOrEqualTo(bar.top), reason: 'my chips above the bottom bar');
          if (g.toAct == 0) expect(find.textContaining('Check'), findsWidgets);
          await t.pumpWidget(const SizedBox());
          PokerDriver.instance.stop();
          await t.pump(const Duration(seconds: 1));
        });
      }
    }
  }
}
