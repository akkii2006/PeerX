// Three phones in one live game, with no direct link between them (as on a
// network that blocks it): everything goes through the server path.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/core.dart';
import 'package:peerx/games/link.dart';
import 'package:peerx/games/registry.dart';
import 'package:peerx/games/rt.dart';
import 'package:peerx/games/store.dart';

final box = <(String, String, String)>[];
final stores = <String, GameStore>{};

class Phone extends GameHost {
  @override
  final String me;
  Phone(this.me);
  @override
  Future<bool> send(String to, String text) async {
    box.add((me, to, text));
    return true;
  }

  @override
  Future<Directory?> dir() async => null;
  @override
  Future<String> nameOf(String id) async => id;
}

Future<void> deliver() async {
  while (box.isNotEmpty) {
    final (from, to, text) = box.removeAt(0);
    if (text.startsWith(gameNotePrefix)) await stores[to]!.receive(from, text);
  }
}

void main() {
  testWidgets('three players: everyone connects and every stick moves its own tank', (t) async {
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final id in ['a', 'b', 'c']) {
      stores[id] = GameStore(Phone(id), gamesById);
    }
    final card = await stores['a']!.create('tank', 'group');
    for (final id in ['b', 'c']) {
      await stores[id]!.join(stores[id]!.invite(card, 'group', 'a')!);
      await deliver();
    }
    await stores['a']!.askStart(stores['a']!.matches[card.match]!);
    await deliver();
    final matches = [for (final id in ['a', 'b', 'c']) stores[id]!.matches[card.match]!];
    expect(matches.map((m) => m.status), everyElement('play'));

    final links = [for (var i = 0; i < 3; i++) GameLink(stores[['a', 'b', 'c'][i]]!, matches[i])];
    for (final l in links) {
      l.open();
    }
    Future<void> run(int ms) async {
      for (var i = 0; i < ms ~/ 50; i++) {
        await deliver();
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    await run(3000);
    expect(links.map((l) => l.ready.value), [true, true, true], reason: 'everyone is in, with no direct link');

    final sims = <TankBattle?>[null, null, null];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(children: [
          for (var i = 0; i < 3; i++)
            Expanded(
              child: RtView(
                key: ValueKey(i),
                ctx: RtCtx(me: i, players: 3, seed: matches[i].seed, names: const ['a', 'b', 'c'], send: links[i].send, inbox: links[i].inbox, finish: (_) {}, connected: () => links[i].ready.value),
                make: (p, s) => sims[i] = TankBattle(p, s),
              ),
            ),
        ]),
      ),
    ));
    await run(500);
    final before = [for (final s in sims) [...s!.pos[2]]];
    // Player c pushes their left stick right.
    final stick = find.descendant(of: find.byKey(const ValueKey(2)), matching: find.byType(FloatStick)).first;
    final g = await t.startGesture(t.getRect(stick).center);
    await g.moveBy(const Offset(45, 0));
    await run(2000);
        for (var i = 0; i < 3; i++) {
      expect(sims[i]!.pos[2][0] - before[i][0], greaterThan(0.05), reason: 'on phone ${'abc'[i]}, c\'s tank moved right');
    }
    await g.up();
    await t.pumpWidget(const SizedBox());
    for (final l in links) {
      unawaited(l.close());
    }
    await t.pump(const Duration(seconds: 1));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
