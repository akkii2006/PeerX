// The rules of every game, and whole matches between two or more players whose
// notes arrive late and out of order.
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:peerx/games/aim.dart';
import 'package:peerx/games/banks.dart';
import 'package:peerx/games/replay.dart';
import 'package:peerx/games/bot.dart';
import 'package:peerx/games/app.dart';
import 'package:peerx/games/board.dart';
import 'package:peerx/games/board2.dart';
import 'package:peerx/games/chess.dart';
import 'package:peerx/games/core.dart';
import 'package:peerx/games/jetpack.dart';
import 'package:peerx/games/party.dart';
import 'package:peerx/games/quiz.dart';
import 'package:peerx/games/race_turns.dart';
import 'package:peerx/games/registry.dart';
import 'package:peerx/games/rt.dart';
import 'package:peerx/games/store.dart';
import 'package:peerx/games/words.dart';

/// Phones joined by a post box that holds notes until told to deliver them.
class Net {
  final box = <(String, String, String)>[]; // from, to, text
  final users = <String, GameStore>{};
  final alerts = <(String, String)>[];
  Random? shuffle;

  Future<void> deliver() async {
    var guard = 0;
    while (box.isNotEmpty) {
      if (++guard > 5000) fail('notes going round for ever');
      final i = shuffle == null ? 0 : shuffle!.nextInt(box.length);
      final (from, to, text) = box.removeAt(i);
      if (text.startsWith(gameAlertPrefix)) {
        alerts.add((to, text));
      } else {
        await users[to]!.receive(from, text);
      }
    }
  }
}

class Phone extends GameHost {
  @override
  final String me;
  final Net net;
  Phone(this.me, this.net);
  @override
  Future<bool> send(String to, String text) async {
    net.box.add((me, to, text));
    return true;
  }

  @override
  Future<Directory?> dir() async => null;
  @override
  Future<String> nameOf(String id) async => id.toUpperCase();
}

/// Two players share a chat of their own; more are a group.
Future<(Net, List<GameStore>, List<GameMatch>)> table(String game, int n) async {
  final net = Net();
  final users = [for (var i = 0; i < n; i++) GameStore(Phone('p$i', net), gamesById)];
  for (final u in users) {
    net.users[u.me] = u;
  }
  final direct = n == 2;
  final card = await users[0].create(game, direct ? 'p1' : 'group', peer: direct ? 'p1' : null);
  final read = GameCard.parse(card.encode())!;
  for (var i = 1; i < n; i++) {
    final m = users[i].invite(read, direct ? 'p0' : 'group', 'p0')!;
    if (!direct) expect(await users[i].join(m), true);
    await net.deliver();
  }
  final host = users[0].matches[card.match]!;
  if (host.status == 'lobby') await users[0].start(host);
  await net.deliver();
  return (net, users, [for (final u in users) u.matches[card.match]!]);
}

/// A move that is legal right now, for whoever may move, or null.
Map<String, dynamic>? anyMove(GameState s, int p, Random r) {
  if (s is LineGame) return {'x': r.nextInt(s.w), 'y': r.nextInt(s.h)};
  if (s is Reversi) {
    final ok = [for (var i = 0; i < 64; i++) if (s.flips(i, p).isNotEmpty) i];
    return ok.isEmpty ? null : {'a': ok[r.nextInt(ok.length)]};
  }
  if (s is Checkers) {
    final m = s.moves(p);
    return m.isEmpty ? null : {'path': m[r.nextInt(m.length)]};
  }
  if (s is Chess) {
    final m = s.legal();
    if (m.isEmpty) return null;
    final x = m[r.nextInt(m.length)];
    return {'f': x.from, 't': x.to, if (x.promo.isNotEmpty) 'q': x.promo};
  }
  if (s is Dots) return {'h': r.nextInt(2), 'i': r.nextInt(30)};
  if (s is Snakes) return {};
  if (s is Ludo) {
    final o = s.options(p);
    return {'t': o.isEmpty ? -1 : o[r.nextInt(o.length)]};
  }
  if (s is Battleship) return {'x': r.nextInt(100)};
  if (s is TableGame) return {'x': 230 + r.nextInt(540), 'vx': r.nextDouble() * 4000 - 2000, 'vy': r.nextDouble() * 4000 - 2000};
  if (s is ScoreThrows) return {'s': r.nextInt(ScoreThrows.maxPoints(s.kind) + 1), 'x': 0.1, 'y': 0.2};
  if (s is Quiz) return {'r': s.round, 'c': r.nextInt(4)};
  if (s is WordGuess) return {'w': r.nextInt(3) == 0 ? s.word : 'ABOUT', 'k': s.guesses[p].length};
  if (s is Memory) return {'a': r.nextInt(20), 'b': r.nextInt(20)};
  if (s is DrawGuess) {
    if (p == s.artist(s.round)) return r.nextBool() ? {'r': s.round, 'k': s.strokes[s.round]?.length ?? 0, 's': [1, 2, 3, 4]} : {'r': s.round, 'next': 1};
    return {'r': s.round, 'g': r.nextBool() ? s.word(s.round) : 'nope'};
  }
  if (s is LastCard) {
    final ok = [for (var i = 0; i < s.hands[p].length; i++) if (s.playable(s.hands[p][i])) i];
    return ok.isEmpty ? {'draw': 1} : {'c': ok.first, 'col': r.nextInt(4)};
  }
  if (s is Mafia) return {'ph': s.phase, 't': r.nextInt(s.players)};
  if (s is RaceTurns) return {'t': 20000 + r.nextInt(5000), 'path': [1, 2, 3, 4]};
  return null;
}

/// The host's own move that closes a quiz round or a Mafia phase.
Map<String, dynamic>? closing(GameState s) {
  if (s is Quiz && s.allIn) return {'end': s.round, 'had': s.answers[s.round].keys.toList()};
  if (s is Mafia && s.winners == null && s.allIn) return {'ph': s.phase, 'had': s.picks.keys.toList()};
  return null;
}

/// What every phone must agree on.
String shape(GameState s) => switch (s) {
      LineGame g => '${g.cells}',
      Reversi g => '${g.cells}',
      Checkers g => '${g.cells}',
      Chess g => g.b.join(),
      Dots g => '${g.box}${g.h}${g.v}',
      Snakes g => '${g.pos}',
      Ludo g => '${g.tokens}',
      Battleship g => '${g.shots}',
      TableGame g => [for (final d in g.discs) '${d.on} ${d.x} ${d.y}'].join(';'),
      ScoreThrows g => '${g.points}${g.thrown}',
      Quiz g => '${g.round}${g.score}',
      WordGuess g => '${g.guesses}',
      Memory g => '${g.score}${g.turn}',
      DrawGuess g => '${g.round}${g.score}',
      LastCard g => '${g.hands}${g.top}',
      Mafia g => '${g.phase}${g.alive}',
      RaceTurns g => '${g.times}',
      _ => '?',
    };

void main() {
  setUpAll(() => Countries.use(File('assets/games/countries.json').readAsStringSync()));

  test('there are 30 games, each playable some way', () {
    expect(gameList.length, 30);
    expect(gamesById.length, 30);
    for (final g in gameList) {
      expect(g.live != null || (g.create != null && g.view != null), true, reason: g.id);
      expect(g.minPlayers <= g.maxPlayers, true, reason: g.id);
    }
  });

  test('chess moves match the standard counts', () {
    expect(Chess().perft(1), 20);
    expect(Chess().perft(2), 400);
    expect(Chess().perft(3), 8902);
    // A position full of castling, pins, en passant and promotion.
    final k = Chess('r...k..r' 'p.ppqpb.' 'bn..pnp.' '...PN...' '.p..P...' '..N..Q.p' 'PPPBBPPP' 'R...K..R', 'KQkq');
    expect(k.perft(1), 48);
    expect(k.perft(2), 2039);
    final e = Chess('........' '..p.....' '...p....' 'KP.....r' '.R...p.k' '........' '....P.P.' '........', '');
    expect(e.perft(1), 14);
    expect(e.perft(2), 191);
    expect(e.perft(3), 2812);
    // Fool's mate.
    final f = Chess();
    for (final (p, from, to) in const [(0, 53, 45), (1, 12, 28), (0, 54, 38), (1, 3, 39)]) {
      expect(f.apply(p, {'f': from, 't': to}), true);
    }
    expect(f.winners, [1]);
    expect(f.result, 'Checkmate');
  });

  test('boards are laid out right', () {
    expect(ludoTrack.length, 52);
    expect(ludoTrack.toSet().length, 52);
    for (var i = 0; i < 52; i++) {
      final a = ludoTrack[i], b = ludoTrack[(i + 1) % 52];
      expect((a.$1 - b.$1).abs() <= 1 && (a.$2 - b.$2).abs() <= 1, true, reason: 'square $i');
    }
    final fleet = Battleship(5).fleets;
    for (final ships in fleet) {
      expect(ships.map((s) => s.length).toList(), Battleship.sizes);
      expect(ships.expand((s) => s).toSet().length, 17);
    }
    expect(dartScore(0, 0), 50);
    expect(dartScore(0, -0.3), 20);
    expect(dartScore(0, -0.59), 60);
    expect(dartScore(0, -0.95), 40);
    expect(dartScore(2, 0), 0);
    expect(Countries.all.length, greaterThan(100));
    for (final kind in ['country', 'city', 'flag', 'trivia']) {
      for (var seed = 0; seed < 30; seed++) {
        for (final q in Quiz(kind, 2, seed).questions) {
          expect(q.options.toSet().length, 4, reason: '$kind ${q.options}');
          expect(q.right >= 0 && q.right < 4, true);
        }
      }
    }
  });

  test('the question and word lists are full and clean', () {
    expect(triviaByTopic.length, triviaTopics.length);
    final asked = <String>{};
    for (var i = 0; i < triviaTopics.length; i++) {
      final lines = triviaByTopic[i];
      expect(lines.length, greaterThanOrEqualTo(100), reason: '${triviaTopics[i]} has ${lines.length}');
      for (final t in lines) {
        expect({t.$2, ...t.$3}.length, 4, reason: '${t.$1} repeats an answer');
        expect(asked.add(t.$1), true, reason: 'asked twice: ${t.$1}');
      }
    }
    expect(cityClues.length, greaterThanOrEqualTo(200), reason: '${cityClues.length}');
    expect({for (final c in cityClues) c.$1}.length, cityClues.length);
    expect(answers.length, 2000);
    expect(answers.every((w) => RegExp(r'^[A-Z]{5}$').hasMatch(w) && isWord(w)), true);
    expect(isWord('AAAAA') || isWord('XQZVK'), false);
    expect(isWord('HOUSE') && isWord('CRANE'), true);
    final sports = Quiz('trivia', 2, 4)..topic = 7;
    final lines = {for (final t in triviaByTopic[7]) t.$1};
    expect(sports.questions.every((q) => lines.contains(q.ask)), true);
  });

  test('a table game plays out the same every time', () {
    for (final make in [() => Carrom(2), () => Pool(9)]) {
      final a = make(), b = make();
      final r = Random(4);
      for (var i = 0; i < 40 && a.winners == null; i++) {
        final m = anyMove(a, a.turn, r)!;
        final p = a.turn;
        expect(a.apply(p, Map.of(m)), b.apply(p, Map.of(m)));
        expect(shape(a), shape(b));
        for (final d in a.discs.where((d) => d.on)) {
          expect(d.x.isFinite && d.y.isFinite && d.x >= 0 && d.x <= a.w && d.y >= 0 && d.y <= a.h, true);
        }
      }
    }
  });

  // Poker needs each phone's part of the fair deal: test/poker_test.dart plays it.
  for (final info in gameList.where((g) => g.create != null && g.id != 'poker')) {
    test('${info.name}: whole matches stay in step', () async {
      for (var seed = 0; seed < 3; seed++) {
        final n = seed == 2 ? info.maxPlayers : info.minPlayers;
        final (net, users, matches) = await table(info.id, n);
        for (final m in matches) {
          expect(m.status, 'play');
          expect(m.seed, matches.first.seed);
          expect(m.players, matches.first.players);
        }
        final r = Random(seed * 7 + 1);
        net.shuffle = Random(seed);
        var moves = 0;
        for (var turn = 0; turn < 900 && matches.first.status == 'play'; turn++) {
          final i = r.nextInt(n);
          final s = matches[i].state!;
          if (s.winners == null && s.canMove(i)) {
            final m = anyMove(s, i, r);
            if (m != null && await users[i].move(matches[i], m)) moves++;
          }
          final close = closing(matches[0].state!);
          if (close != null) await users[0].move(matches[0], close);
          // Sometimes notes pile up before they arrive.
          if (r.nextInt(3) == 0) await net.deliver();
        }
        await net.deliver();
        final close = matches[0].state == null ? null : closing(matches[0].state!);
        if (close != null) {
          await users[0].move(matches[0], close);
          await net.deliver();
        }
        expect(moves, greaterThan(0), reason: info.id);
        for (final m in matches.skip(1)) {
          expect(shape(m.state!), shape(matches.first.state!), reason: '${info.id} seed $seed players $n');
          expect(m.status, matches.first.status);
        }
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('a phone that missed moves asks for them and catches up', () async {
    final (net, users, matches) = await table('connect4', 2);
    expect(await users[0].move(matches[0], {'x': 0}), true);
    net.box.clear(); // lost
    expect(matches[1].log, isEmpty);
    await users[1].resync(matches[1]);
    await net.deliver();
    expect(matches[1].log.length, 1);
    expect(await users[1].move(matches[1], {'x': 1}), true);
    await net.deliver();
    expect(shape(matches[0].state!), shape(matches[1].state!));
  });

  test('strangers and forged notes change nothing', () async {
    final (net, users, matches) = await table('ttt', 2);
    await users[0].receive('evil', '${gameNotePrefix}{"m":"${matches[0].id}","k":"mv","mv":{"i":"z","p":0,"n":0,"d":{"x":0,"y":0}}}');
    expect(matches[0].log, isEmpty);
    // p1 pretending to be p0
    await users[0].receive('p1', '${gameNotePrefix}{"m":"${matches[0].id}","k":"mv","mv":{"i":"y","p":0,"n":0,"d":{"x":0,"y":0}}}');
    expect(matches[0].log, isEmpty);
    await users[0].receive('p1', '${gameNotePrefix}garbage');
    // a start with a different number than was promised is refused
    final card = await users[0].create('ttt', 'group');
    final m = users[1].invite(card, 'group', 'p0')!;
    await users[1].receive('p0', '${gameNotePrefix}{"m":"${card.match}","k":"start","g":"ttt","p":["p0","p1"],"nm":{},"hn":"cheat","no":{}}');
    expect(m.status, 'lobby');
    net.box.clear();
  });

  test('a game with one person starts at once, without them accepting', () async {
    final net = Net();
    final a = GameStore(Phone('p0', net), gamesById), b = GameStore(Phone('p1', net), gamesById);
    net.users['p0'] = a;
    net.users['p1'] = b;
    final card = await a.create('chess', 'p1', peer: 'p1');
    final mine = a.matches[card.match]!;
    expect(mine.status, 'play');
    // White moves before black has even opened the card.
    expect(await a.move(mine, {'f': 52, 't': 36}), true);
    await net.deliver();
    expect(b.matches, isEmpty);
    final read = GameCard.parse(card.encode())!;
    expect(read.name, 'Chess');
    final theirs = b.invite(read, 'p0', 'p0')!;
    expect(theirs.status, 'play');
    await b.resync(theirs);
    await net.deliver();
    expect((theirs.state! as Chess).b.join(), (mine.state! as Chess).b.join());
    expect(await b.move(theirs, {'f': 12, 't': 28}), true);
    await net.deliver();
    expect(mine.log.length, 2);
    // A card passed on to someone else's chat opens nothing.
    final c = GameStore(Phone('p2', net), gamesById);
    expect(c.invite(read, 'somewhere-else', 'p1'), isNull);
  });

  test('leaving ends it for both, and a new game ends the old', () async {
    final net = Net();
    final a = GameStore(Phone('p0', net), gamesById), b = GameStore(Phone('p1', net), gamesById);
    net.users['p0'] = a;
    net.users['p1'] = b;
    // Turned down before it was ever opened.
    final one = await a.create('chess', 'p1', peer: 'p1');
    await a.quit(a.matches[one.match]!);
    await net.deliver();
    expect(a.matches[one.match]!.status, 'done');
    final late = b.invite(one, 'p0', 'p0')!;
    expect(late.status, 'done');
    expect(late.quit, 'p0');
    // Both in a game, one leaves.
    final two = await a.create('checkers', 'p1', peer: 'p1');
    final theirs = b.invite(two, 'p0', 'p0')!;
    await b.quit(theirs);
    await net.deliver();
    expect(a.matches[two.match]!.status, 'done');
    expect(a.matches[two.match]!.quit, 'p1');
    expect(a.matches[two.match]!.winners, isEmpty);
    expect(await a.move(a.matches[two.match]!, {'path': [40, 33]}), false);
    // Only one open at a time.
    final three = await a.create('ttt', 'p1', peer: 'p1');
    b.invite(three, 'p0', 'p0');
    final four = await a.create('reversi', 'p1', peer: 'p1');
    await net.deliver();
    for (final s in [a, b]) {
      expect(s.matches[three.match]!.status, 'done', reason: s.me);
    }
    expect(a.matches.values.where((m) => m.status != 'done').length, 1);
    b.invite(four, 'p0', 'p0');
    expect(b.matches.values.where((m) => m.status != 'done').length, 1);
    // A stranger can't end it.
    await a.receive('evil', '$gameNotePrefix{"m":"${four.match}","k":"quit"}');
    expect(a.matches[four.match]!.status, 'play');
  });

  test('the choices for a match travel with its card', () async {
    final net = Net();
    final a = GameStore(Phone('p0', net), gamesById), b = GameStore(Phone('p1', net), gamesById);
    net.users['p0'] = a;
    net.users['p1'] = b;
    const chosen = {'md': 2, 'mp': 7, 'mn': 10, 'bt': 4, 'lv': 2, 'sd': 1};
    final card = await a.create('jetpack', 'p1', peer: 'p1', options: chosen);
    expect(GameCard.parse(card.encode())!.options, chosen);
    expect(b.invite(GameCard.parse(card.encode())!, 'p0', 'p0')!.options, chosen);
    expect(cleanOptions({'md': 'x', 'a very long key': 1, 'mp': 2}), {'mp': 2});
    expect(cleanOptions('nonsense'), isEmpty);
  });

  test('in a group, anyone who joined can start once two are in', () async {
    final net = Net();
    final users = [for (var i = 0; i < 3; i++) GameStore(Phone('p$i', net), gamesById)];
    for (final u in users) {
      net.users[u.me] = u;
    }
    final card = await users[0].create('ludo', 'group');
    final host = users[0].matches[card.match]!;
    expect(users[0].canStart(host), false, reason: 'alone');
    final m1 = users[1].invite(card, 'group', 'p0')!;
    expect(users[1].canStart(m1), false, reason: 'not joined yet');
    await users[1].join(m1);
    await net.deliver();
    expect(m1.players, ['p0', 'p1'], reason: 'the host told who is in');
    expect(users[1].canStart(m1), true);
    // The joiner starts it; the host's phone does it with nobody looking.
    await users[1].askStart(m1);
    await net.deliver();
    expect(host.status, 'play');
    expect(m1.status, 'play');
    expect(m1.seed, host.seed);
    // A third can't start someone else's game they never joined.
    final m2 = users[2].invite(card, 'group', 'p0')!;
    expect(users[2].canStart(m2), false);
  });

  test('both phones see each other in a group game, even joining late', () async {
    final net = Net();
    final a = GameStore(Phone('p0', net), gamesById), b = GameStore(Phone('p1', net), gamesById);
    net.users['p0'] = a;
    net.users['p1'] = b;
    final card = await a.create('trivia', 'group');
    final ma = a.matches[card.match]!;
    await a.enter(ma);
    final mb = b.invite(card, 'group', 'p0')!;
    await b.enter(mb);
    await b.join(mb);
    await net.deliver();
    await a.askStart(ma);
    await net.deliver();
    await a.beat(ma);
    await b.beat(mb);
    await net.deliver();
    expect(a.allHere(ma), true);
    expect(b.allHere(mb), true);
  });

  test('play again: one rematch for both, even when both tap at once', () async {
    for (final together in [false, true]) {
      final net = Net();
      final a = GameStore(Phone('p0', net), gamesById), b = GameStore(Phone('p1', net), gamesById);
      net.users['p0'] = a;
      net.users['p1'] = b;
      final card = await a.create('ttt', 'p1', peer: 'p1');
      final ma = a.matches[card.match]!, mb = b.invite(card, 'p0', 'p0')!;
      for (final (p, x, y) in const [(0, 0, 0), (1, 0, 1), (0, 1, 0), (1, 1, 1), (0, 2, 0)]) {
        await (p == 0 ? a.move(ma, {'x': x, 'y': y}) : b.move(mb, {'x': x, 'y': y}));
        await net.deliver();
      }
      expect([ma.status, mb.status], ['done', 'done']);
      final ra = await a.rematch(ma);
      if (!together) await net.deliver();
      final rb = await b.rematch(mb);
      await net.deliver();
      expect(ra!.$2, true);
      final wa = a.replacedBy[ra.$1.match] ?? ra.$1.match, wb = b.replacedBy[rb!.$1.match] ?? rb.$1.match;
      expect(wa, wb, reason: together ? 'both tapped' : 'one after the other');
      expect(a.matches[wa]!.status, 'play');
      expect(b.matches[wb]!.status, 'play');
      expect(a.matches[wa]!.seed, b.matches[wb]!.seed);
      final first = a.myPlace(a.matches[wa]!) == 0 ? a : b;
      expect(await first.move(first.matches[wa]!, {'x': 1, 'y': 1}), true);
      await net.deliver();
      expect([a.matches[wa]!.log.length, b.matches[wb]!.log.length], [1, 1]);
    }
  });

  test('a late third player is told the game is full', () async {
    final net = Net();
    final users = [for (var i = 0; i < 3; i++) GameStore(Phone('p$i', net), gamesById)];
    for (final u in users) {
      net.users[u.me] = u;
    }
    final card = await users[0].create('chess', 'group');
    for (var i = 1; i < 3; i++) {
      await users[i].join(users[i].invite(card, 'group', 'p0')!);
      await net.deliver();
    }
    expect(users[1].matches[card.match]!.status, 'play');
    expect(users[2].full, contains(card.match));
  });

  test('presence: both here, then one leaves', () async {
    final (net, users, matches) = await table('checkers', 2);
    await users[0].enter(matches[0]);
    await net.deliver();
    expect(users[0].allHere(matches[0]), false);
    await users[1].enter(matches[1]);
    await net.deliver();
    expect(users[0].allHere(matches[0]), true);
    expect(users[1].allHere(matches[1]), true);
    expect(matches[0].met && matches[1].met, true);
    await users[1].leave(matches[1]);
    await net.deliver();
    expect(users[0].allHere(matches[0]), false);
    await users[0].callOver(matches[0]);
    await net.deliver();
    expect(net.alerts.where((a) => a.$1 == 'p1'), isNotEmpty);
  });

  test('the computer plays every board game to the end, and hard beats random play', () async {
    for (final game in botGames) {
      var lost = 0;
      for (var seed = 0; seed < 4; seed++) {
        final store = GameStore(Phone('p0', Net()), gamesById);
        final m = await store.createSolo(game, bot: 2);
        final r = Random(seed);
        for (var turn = 0; turn < 600 && m.status == 'play'; turn++) {
          final s = m.state!;
          if (s.canMove(1)) {
            final copy = (s as dynamic).copy() as GameState;
            final move = botMove(copy, hard: seed.isEven, seed: seed, millis: 40);
            expect(move, isNotNull, reason: game);
            expect(await store.move(m, move!, as: 1), true, reason: '$game $move');
          } else {
            final move = anyMove(s, 0, r);
            if (move != null) await store.move(m, move);
          }
        }
        if (seed.isEven && (m.winners?.contains(0) ?? false)) lost++;
        if (seed == 0) expect(m.status, 'done', reason: game);
      }
      expect(lost, 0, reason: '$game: the hard computer lost to random moves');
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('the computer takes a win and blocks one', () {
    final a = LineGame(3, 3, 3)..cells.setAll(0, [1, 1, -1, 0, 0, -1, -1, -1, -1])..turn = 1;
    expect(botMove(a, hard: true, seed: 1), {'x': 2, 'y': 0});
    final b = LineGame(3, 3, 3)..cells.setAll(0, [0, 0, -1, -1, 1, -1, -1, -1, -1])..turn = 1;
    expect(botMove(b, hard: true, seed: 1), {'x': 2, 'y': 0});
  });

  test('games for one keep the best score', () async {
    for (final game in soloGames) {
      final store = GameStore(Phone('p0', Net()), gamesById);
      final m = await store.createSolo(game);
      final r = Random(2);
      for (var turn = 0; turn < 4000 && m.status == 'play'; turn++) {
        final s = m.state!;
        final close = closing(s);
        if (close != null) {
          await store.move(m, close);
          continue;
        }
        if (s is Memory) {
          // Play it knowing where things are, so it ends.
          final i = List.generate(20, (i) => i).firstWhere((i) => !s.taken.contains(i));
          await store.move(m, {'a': i, 'b': List.generate(20, (j) => j).firstWhere((j) => j != i && !s.taken.contains(j) && s.cards[j] == s.cards[i])});
          continue;
        }
        if (game == 'carrom' || game == 'pool' || game == 'poker') break; // random shots take too long; poker: test/poker_test.dart
        final move = anyMove(s, 0, r);
        if (move != null) await store.move(m, move);
      }
      if (game == 'carrom' || game == 'pool' || game == 'poker') {
        expect(m.status, 'play');
        continue;
      }
      expect(m.status, 'done', reason: game);
      final names = ['Asha'];
      final result = store.resultOf(m, names)!;
      expect(result.title, startsWith('Asha '), reason: game);
      if (store.soloScore(m) != null) expect(store.records[game]?['v'], store.soloScore(m), reason: game);
    }
  });

  test('alone, a scratch or a miss keeps it my turn', () {
    final pool = Pool(3, alone: true);
    final r = Random(1);
    for (var i = 0; i < 60 && pool.winners == null; i++) {
      expect(pool.apply(0, {'vx': r.nextDouble() * 3000 - 1500, 'vy': r.nextDouble() * 3000 - 1500}), true);
      expect(pool.turn, 0);
    }
    final carrom = Carrom(1);
    for (var i = 0; i < 40 && carrom.winners == null; i++) {
      expect(carrom.apply(0, {'x': 500, 'vx': r.nextDouble() * 3000 - 1500, 'vy': -1500}), true);
      expect(carrom.turn, 0);
    }
  });

  test('a shared game replays to the same end', () async {
    for (final game in replayable) {
      final info = gamesById[game]!;
      final (net, users, matches) = await table(game, info.minPlayers);
      final r = Random(11);
      for (var turn = 0; turn < 900 && matches.first.status == 'play'; turn++) {
        final i = r.nextInt(matches.length);
        final s = matches[i].state!;
        if (s.canMove(i)) {
          final move = anyMove(s, i, r);
          if (move != null) await users[i].move(matches[i], move);
        }
        await net.deliver();
      }
      final m = matches.first;
      // Some of these never finish with random play; finished or not, the moves must replay.
      m.status = 'done';
      final sent = users[0].resultOf(m, ['A', 'B'])!;
      final read = GameResult.parse(sent.encode())!;
      expect(read.title, sent.title);
      expect(read.moves.length, m.log.length, reason: game);
      expect(shape(replayState(read, read.moves.length)!), shape(m.state!), reason: game);
      expect(replayState(read, 0), isNotNull);
    }
    expect(GameResult.parse('${gameResultPrefix}nonsense'), isNull);
    const odd = GameResult('chess', 'Chess', 't', ['a', 'b'], 1, [], [(0, {'f': 'x'}), (7, {})]);
    expect(replayState(GameResult.parse(odd.encode())!, 2), isNotNull);
    expect(replayState(const GameResult('mafia', 'Mafia', 't', ['a'], 1, [], []), 0), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('old game cards are cleared two hours on', () {
    const sent = 1000000;
    final hour = const Duration(hours: 1).inMilliseconds;
    expect(gameCardIsStale(null, sent, sent + hour), false);
    expect(gameCardIsStale(null, sent, sent + 3 * hour), true);
    final m = GameMatch(id: 'abcdefgh', game: 'ttt', host: 'a', chat: 'b', players: ['a'], at: sent + 2 * hour);
    expect(gameCardIsStale(m, sent, sent + 3 * hour), false);
    expect(gameCardIsStale(m, sent, sent + 5 * hour), true);
  });

  test('live games run for minutes without breaking', () {
    final makes = <RtSim Function(int, int)>[AirHockey.new, TableTennis.new, TankBattle.new, QuickDraw.new, Racing.new, Jetpack.new];
    for (final make in makes) {
      for (var seed = 0; seed < 3; seed++) {
        final players = make == AirHockey.new || make == TableTennis.new ? 2 : 4;
        final host = make(players, seed), other = make(players, seed);
        final r = Random(seed);
        for (var f = 0; f < 60 * 120 && host.winners == null; f++) {
          if (f % 10 == 0) {
            for (var p = 0; p < players; p++) {
              double axis() => r.nextDouble() * 2 - 1;
              host.input(p, {'x': r.nextDouble(), 'y': r.nextDouble(), 'mx': axis(), 'my': axis(), 'ax': axis(), 'ay': axis(), 's': axis(), 'g': 1, 'b': r.nextInt(5) == 0 ? 1 : 0, 'r': host is QuickDraw ? host.round : 0, 'ms': 150 + r.nextInt(300)});
            }
          }
          host.step(1 / 60);
          if (f % 3 == 0) other.load(host.snap());
        }
        other.load(host.snap());
        expect(other.status(0, (p) => '$p'), host.status(0, (p) => '$p'));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
