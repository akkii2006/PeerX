// The jetpack shooter: its maps, every way of playing it against bots, and how
// a phone that only watches keeps up over a bad connection.
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/jetpack.dart';
import 'package:peerx/games/jetpack_bots.dart';
import 'package:peerx/games/jetpack_core.dart';
import 'package:peerx/games/jetpack_maps.dart';
import 'package:peerx/games/netcode.dart';
import 'package:peerx/games/rt.dart';

void main() {
  test('every spawn, pickup, base and hill is in the open and can be reached', () {
    expect(jetMaps.length, greaterThanOrEqualTo(8));
    for (var i = 0; i < jetMaps.length; i++) {
      final w = JetWorld(2, 1, JetOptions(map: i));
      final map = w.map;
      final bots = JetBots(w);
      final spots = [...map.spawns, ...map.items, ...map.bases, ...map.hills];
      for (final s in spots) {
        expect(w.fits(s.dx, s.dy), true, reason: '${map.name}: $s is inside a wall');
      }
      // Walk the open squares from the first spawn.
      final cols = bots.cols, open = bots.open;
      int cell(Offset p) => (p.dy / 0.09).floor() * cols + (p.dx / 0.09).floor();
      final seen = <int>{cell(map.spawns.first)};
      final queue = [...seen];
      while (queue.isNotEmpty) {
        final c = queue.removeLast();
        for (final n in [if (c % cols > 0) c - 1, if (c % cols < cols - 1) c + 1, c - cols, c + cols]) {
          if (n >= 0 && n < open.length && open[n] && seen.add(n)) queue.add(n);
        }
      }
      for (final s in spots) {
        final near = [for (var dy = -1; dy <= 1; dy++) for (var dx = -1; dx <= 1; dx++) cell(s) + dy * cols + dx];
        expect(near.any(seen.contains), true, reason: '${map.name}: nothing can get to $s');
      }
      // A soldier can pick up everything.
      for (final it in w.items) {
        final m = w.men[0]
          ..x = it.at.dx
          ..y = it.at.dy
          ..hp = 40
          ..armor = 0
          ..main = -1
          ..safe = 5
          ..vx = 0
          ..vy = 0;
        w.step(1 / 60);
        expect(it.back > 0, true, reason: '${map.name}: ${it.kind} at ${it.at} is not picked up (${m.x}, ${m.y})');
      }
    }
  });

  test('every gun fires and can hurt', () {
    for (var g = 0; g < guns.length; g++) {
      final w = JetWorld(2, 3, const JetOptions(map: 0));
      final a = w.men[0], b = w.men[1];
      a
        ..x = 1.0
        ..y = w.map.h - 0.15
        ..safe = 0
        ..main = g == 0 ? -1 : g
        ..ammo = guns[g].ammo
        ..usingMain = g > 0
        ..ax = 1
        ..ay = 0;
      b
        ..x = 1.2
        ..y = w.map.h - 0.15
        ..safe = 0;
      w.items.clear();
      for (var i = 0; i < 200 && b.hp == 100 && b.deaths == 0; i++) {
        w.step(1 / 60);
      }
      expect(b.hp < 100 || b.deaths > 0, true, reason: guns[g].name);
    }
  });

  for (var mode = 0; mode < jetModes.length; mode++) {
    test('${jetModes[mode]}: bots play it through to the end', () {
      var kills = 0, decided = 0;
      for (var seed = 0; seed < 4; seed++) {
        final game = Jetpack(1, seed, JetOptions(mode: mode, map: (mode + seed * 2) % jetMaps.length, minutes: 3, bots: 5, level: 2).toMap());
        final w = game.w;
        expect(w.total, 6);
        for (var f = 0; f < 60 * 185 && game.winners == null; f++) {
          game.step(1 / 60);
          if (f % 6 == 0) game.feel(0);
          for (final m in w.men) {
            expect(m.x.isFinite && m.y.isFinite, true);
          }
        }
        expect(game.winners, isNotNull, reason: 'seed $seed never ended');
        kills += w.men.fold(0, (a, m) => a + m.kills);
        if (game.winners!.isNotEmpty) decided++;
      }
      // Bots that never find each other would be no game at all.
      expect(kills, greaterThan(20), reason: jetModes[mode]);
      expect(decided, greaterThan(0));
    }, timeout: const Timeout(Duration(minutes: 4)));
  }

  test('a picture of the game says it all, and stays small', () {
    final host = Jetpack(2, 4, const JetOptions(mode: 2, map: 7, bots: 4, level: 2).toMap());
    final other = Jetpack(2, 4, const JetOptions(mode: 2, map: 7, bots: 4, level: 2).toMap());
    var biggest = 0;
    for (var f = 0; f < 60 * 60; f++) {
      host.step(1 / 60);
      if (f % 3 == 0) {
        final text = jsonEncode({...host.snap(), '~k': f});
        biggest = max(biggest, text.length);
        other.load(jsonDecode(text) as Map<String, dynamic>);
      }
    }
    other.load(jsonDecode(jsonEncode(host.snap())) as Map<String, dynamic>);
    expect(other.status(1, (p) => '$p'), host.status(1, (p) => '$p'));
    expect([for (final m in other.w.men) m.kills], [for (final m in host.w.men) m.kills]);
    // It has to fit down the connection twenty times a second.
    expect(biggest, lessThan(12000), reason: 'a picture reached $biggest characters');
  });

  test('over a slow, jumbled connection the ball moves smoothly', () {
    final host = TableTennis(2, 3), guest = TableTennis(2, 3);
    final smooth = Smoother();
    final r = Random(5);
    final inFlight = <(int, Map<String, dynamic>)>[];
    final seenX = <double>[], seenY = <double>[], mineX = <double>[];
    for (var f = 0; f < 600; f++) {
      host.input(0, {'x': 0.5});
      host.input(1, {'x': 0.5});
      host.step(1 / 60);
      // 40 to 140 ms late, so some overtake others; a few never come.
      if (f % 3 == 0 && r.nextInt(10) > 0) inFlight.add((f + 3 + r.nextInt(6), jsonDecode(jsonEncode({...host.snap(), '~k': f})) as Map<String, dynamic>));
      for (final m in inFlight.where((m) => m.$1 <= f).toList()) {
        smooth.push(m.$2);
        inFlight.remove(m);
      }
      final at = smooth.advance(1);
      if (at == null) continue;
      guest.load(guest.blend(at.a, at.b, at.t));
      guest.predict(1, {'x': 0.2}, 1 / 60);
      if (f > 100 && host.score[0] + host.score[1] == 0) {
        seenX.add(guest.ball[0]);
        seenY.add(guest.ball[1]);
      }
      if (f > 100) mineX.add(guest.padX[1]);
    }
    // No jumps: never more than a few frames' travel at once.
    for (var i = 1; i < seenY.length; i++) {
      expect((seenY[i] - seenY[i - 1]).abs(), lessThan(0.08), reason: 'the ball jumped at frame $i');
    }
    // My own paddle goes where my finger is and stays there.
    expect(mineX.last, closeTo(0.8, 0.001));
    expect(mineX.skip(20).every((x) => (x - 0.8).abs() < 0.001), true, reason: 'the paddle shook');
  });

  test('pictures that come late or twice are dropped', () {
    final s = Smoother();
    expect(s.push({'~k': 30, 'x': 1.0}), true);
    expect(s.push({'~k': 30, 'x': 9.0}), false);
    expect(s.push({'~k': 27, 'x': 9.0}), false);
    expect(s.push({'x': 9.0}), false);
    expect(s.push({'~k': 33, 'x': 2.0}), true);
    expect(blendJson({'a': 1.0, 'n': 2, 'l': [0.0, 5.0], 's': 'x'}, {'a': 2.0, 'n': 3, 'l': [1.0, 0.0], 's': 'y'}, 0.25), {'a': 1.25, 'n': 2, 'l': [0.25, 0.0], 's': 'x'});
  });
}
