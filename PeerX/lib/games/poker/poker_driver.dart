// Runs a phone's part in every poker game it's in, whether the table is on
// screen or not: its share of the fair deal, keys, showing, and (on the
// starter's phone) the bots, the next hand, and time running out.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:path_provider/path_provider.dart';
import '../app.dart';
import '../store.dart';
import 'poker.dart';
import 'poker_crypto.dart';
import 'poker_play.dart';

class PokerDriver {
  PokerDriver._();
  static final instance = PokerDriver._();

  bool _started = false;
  final _busy = <String>{};
  final _secrets = <String, HandSecrets>{};
  bool _loaded = false;
  Timer? _clock;
  final _endSeen = <String, DateTime>{};
  final _turnSeen = <String, DateTime>{};
  final _stallSeen = <String, (String, DateTime)>{};
  final _checkedHands = <String>{};
  final _r = math.Random();

  GameStore? _store;

  void start() {
    if (_started && identical(_store, Games.store)) return;
    _store?.removeListener(_kick);
    _started = true;
    _store = Games.store;
    _store!.addListener(_kick);
    _kick();
  }

  void stop() {
    _store?.removeListener(_kick);
    _store = null;
    _clock?.cancel();
    _clock = null;
    _started = false;
  }

  Future<File> _file() async => File('${(await getApplicationDocumentsDirectory()).path}/games/poker_keys.json');

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final j = jsonDecode(await (await _file()).readAsString()) as Map;
      for (final e in j.entries) {
        _secrets['${e.key}'] = HandSecrets.fromJson(e.value as Map);
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({for (final e in _secrets.entries) e.key: e.value.toJson()}), flush: true);
    } catch (_) {}
  }

  /// This phone's keys for [seat] in this hand (made the first time, kept).
  Future<HandSecrets> secretsFor(GameMatch m, int hand, int seat) async {
    await _load();
    final k = '${m.id}/$hand/$seat';
    final had = _secrets[k];
    if (had != null) return had;
    final s = HandSecrets.fresh();
    _secrets[k] = s;
    // Old hands' keys go (they were all shown at the end anyway).
    _secrets.removeWhere((key, _) {
      final parts = key.split('/');
      return parts[0] == m.id && (int.tryParse(parts[1]) ?? 0) < hand - 2;
    });
    await _save();
    return s;
  }

  HandSecrets? known(GameMatch m, int hand, int seat) => _secrets['${m.id}/$hand/$seat'];

  /// My two cards in this hand, once everyone's keys are in.
  List<int>? myCards(GameMatch m) {
    final g = m.state;
    if (g is! Poker) return null;
    final me = Games.store.myPlace(m);
    return holeCards(g, me, known(m, g.hand, me));
  }

  void _kick() {
    // A clock only while a poker game is being played (nothing ticks otherwise).
    final playing = Games.store.matches.values.any((m) => m.game == 'poker' && m.status == 'play');
    if (playing && _clock == null) _clock = Timer.periodic(const Duration(seconds: 1), (_) => _kick());
    if (!playing && _clock != null) {
      _clock!.cancel();
      _clock = null;
    }
    for (final m in Games.store.matches.values) {
      if (m.game != 'poker' || m.status != 'play' || m.state is! Poker) continue;
      if (_busy.contains(m.id)) continue;
      _busy.add(m.id);
      unawaited(_tick(m).whenComplete(() => _busy.remove(m.id)));
    }
  }

  Future<bool> _send(GameMatch m, int seat, Map<String, dynamic> d) {
    final me = Games.store.myPlace(m);
    return Games.store.move(m, {...d, if (seat != me) 's': seat});
  }

  Future<void> _tick(GameMatch m) async {
    final g = m.state as Poker;
    final me = Games.store.myPlace(m);
    if (me < 0) return;
    final host = me == 0;
    final mine = [me, if (host) for (var s = 0; s < g.seats.length; s++) if (g.isBot(s)) s];
    final now = DateTime.now();

    // ── The starter's phone: the next hand, the end ──
    if (host) {
      final humansIn = [for (var s = 0; s < g.seats.length; s++) if (!g.isBot(s) && !g.seats[s].left && (g.seats[s].chips > 0 || g.canRebuy(s) || g.seats[s].wantsRebuy)) s];
      if ((g.phase == Phase.waiting || g.phase == Phase.end) && humansIn.isEmpty) {
        await _send(m, me, {'k': 'end'});
        return;
      }
      if (g.phase == Phase.end) _endSeen.putIfAbsent('${m.id}/${g.hand}', () => now);
      final endedAt = _endSeen['${m.id}/${g.hand}'];
      final pause = g.wonBy >= 0 ? 3 : 5;
      if (g.readyForHand && (g.phase == Phase.waiting || (endedAt != null && now.difference(endedAt).inSeconds >= pause))) {
        await _send(m, me, {'k': 'hand', 'h': g.hand + 1, 't': now.millisecondsSinceEpoch});
        return;
      }
    }

    // ── The deal ──
    final c = g.cryptoSeat;
    if (c >= 0 && mine.contains(c)) {
      final sec = await secretsFor(m, g.hand, c);
      final deck = [...g.deck];
      final shuffle = g.phase == Phase.shuffle;
      final h = g.hand;
      final out = await Isolate.run(() => shuffle ? shuffleStep(deck, sec.global) : lockStep(deck, sec.global, sec.cards));
      if (g.hand == h && g.cryptoSeat == c) await _send(m, c, {'k': shuffle ? 'shuf' : 'lock', 'h': h, 'd': out});
      return;
    }

    // ── Keys, showing, and every key after the hand ──
    if (g.phase.index >= Phase.play.index && g.phase != Phase.over) {
      for (final s in mine) {
        if (!g.inHand.contains(s)) continue;
        final sec = await secretsFor(m, g.hand, s);
        final k = owedKeys(g, s, sec);
        if (k != null) {
          await _send(m, s, k);
          return;
        }
        final show = owedShow(g, s, sec, holeCards(g, s, sec));
        if (show != null) {
          await _send(m, s, show);
          return;
        }
        final rev = owedReveal(g, s, sec);
        if (rev != null) {
          await _send(m, s, rev);
          return;
        }
      }
    }

    // ── Checking the deal, once everyone showed their keys ──
    final hk = '${m.id}/${g.hand}';
    if (g.phase == Phase.end && !g.voided && !_checkedHands.contains(hk) && g.inHand.isNotEmpty && g.inHand.every(g.revealed.containsKey) && g.shuffles.length == g.inHand.length) {
      _checkedHands.add(hk);
      final sh = [for (final x in g.shuffles) [...x]], lk = [for (final x in g.locks) [...x]], ks = [for (final s in g.inHand) g.revealed[s]!];
      final ok = await Isolate.run(() => checkDeal(sh, lk, ks));
      if (!ok) await _send(m, me, {'k': 'cheat', 'h': g.hand});
      return;
    }

    if (!host) return;

    // ── Bots' turns ──
    if (g.phase == Phase.play && g.toAct >= 0 && g.isBot(g.toAct)) {
      final s = g.toAct;
      final key = '${m.id}/${g.hand}/${g.street}/$s/${g.said.length}/${g.currentBet}';
      final seen = _turnSeen.putIfAbsent(key, () => now);
      // A moment's thought, like a person.
      if (now.difference(seen).inMilliseconds < 900 + _r.nextInt(1400)) return;
      final sec = await secretsFor(m, g.hand, s);
      final hole = holeCards(g, s, sec);
      if (hole == null) return;
      final level = g.opt.botLevel;
      final seed = _r.nextInt(1 << 30);
      final d = await Isolate.run(() => botDecision(g, s, hole, level, math.Random(seed)));
      if (g.toAct == s) await _send(m, s, {'k': 'act', 'h': g.hand, ...d});
      return;
    }

    // ── Time running out ──
    if (g.phase == Phase.play && g.toAct >= 0 && g.opt.timer > 0) {
      final key = '${m.id}/${g.hand}/${g.street}/${g.toAct}/${g.said.length}/${g.currentBet}';
      final seen = _turnSeen.putIfAbsent(key, () => now);
      if (now.difference(seen).inMilliseconds > g.opt.timer * 1000 + 1500) {
        await _send(m, me, {'k': 'to', 'h': g.hand, 's': g.toAct});
        return;
      }
    }

    // ── A deal stuck on someone who's gone ──
    if (g.phase == Phase.shuffle || g.phase == Phase.lock || g.phase == Phase.reveal || g.phase == Phase.showdown) {
      final sig = '${g.hand}/${g.phase.name}/${g.cryptoTurn}/${g.keys.length}/${g.showTurn}';
      final had = _stallSeen[m.id];
      if (had == null || had.$1 != sig) {
        _stallSeen[m.id] = (sig, now);
      } else if (now.difference(had.$2).inSeconds > 60) {
        _stallSeen.remove(m.id);
        await _send(m, me, {'k': 'stall', 'h': g.hand});
      }
    }
  }
}
