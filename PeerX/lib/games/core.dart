import 'dart:math' as math;
import 'package:flutter/material.dart';

/// The rules of one game in progress. Every phone builds it from the same seed
/// and applies the same moves, so they all see the same thing.
abstract class GameState {
  /// Turn games: a move only counts in its exact place. Games where several
  /// people answer at once set this false and check the round themselves.
  bool get ordered => true;

  /// Whether player [p] has something to do now.
  bool canMove(int p);

  /// Applies a move. False if it isn't allowed (now).
  bool apply(int p, Map<String, dynamic> m);

  /// Null while playing; the winners at the end ([] for a draw).
  List<int>? get winners;
}

/// What a game's screen is given.
class GameCtx<T extends GameState> {
  final T state;
  final int me; // my place, or -1 watching
  final List<String> names;
  final void Function(Map<String, dynamic> move) move;
  /// False while the game is paused for someone to arrive (timers stop).
  final bool running;
  /// Whether countdowns run (everyone is in the game).
  final bool clock;
  const GameCtx(this.state, this.me, this.names, this.move, {this.running = true, this.clock = true});
  bool get myTurn => running && me >= 0 && state.winners == null && state.canMove(me);
  String name(int p) => p == me ? 'You' : (p >= 0 && p < names.length ? names[p] : '?');
}

class GameInfo {
  final String id, name, kind;
  final int minPlayers, maxPlayers;

  /// Turn and party games: how to make the rules and the screen.
  final GameState Function(int players, int seed)? create;
  final Widget Function(GameCtx<GameState> c)? view;

  /// Real-time games: played over a direct connection, nothing to replay.
  final Widget Function(RtCtx c)? live;
  const GameInfo(this.id, this.name, this.kind, this.minPlayers, this.maxPlayers, {this.create, this.view, this.live});
}

/// What a real-time game's screen is given. Player 0 (the host) runs the game;
/// the others send what they are doing and draw what the host says.
class RtCtx {
  final int me, players, seed;
  final List<String> names;
  final void Function(Map<String, dynamic> data) send; // to the host, or from the host to everyone
  final Stream<(int, Map<String, dynamic>)> inbox; // (from which player, data)
  final void Function(List<int> winners) finish; // host only
  /// False while someone's connection is down.
  final bool Function()? connected;
  /// Choices made when starting.
  final Map<String, dynamic> options;
  const RtCtx({required this.me, required this.players, required this.seed, required this.names, required this.send, required this.inbox, required this.finish, this.connected, this.options = const {}});
  bool get host => me == 0;
}

/// The same numbers on every phone from the same seed. (dart:math's Random
/// makes no such promise across versions.)
class Rng {
  int _s;
  Rng(int seed) : _s = (seed ^ 0x5DEECE66D) & 0x7FFFFFFF {
    for (var i = 0; i < 4; i++) {
      next(10);
    }
  }
  int next(int n) {
    _s = (_s * 1103515245 + 12345) & 0x7FFFFFFF;
    return ((_s >> 16) * n) >> 15;
  }

  double unit() => next(10000) / 10000;

  List<T> shuffled<T>(Iterable<T> items) {
    final l = [...items];
    for (var i = l.length - 1; i > 0; i--) {
      final j = next(i + 1);
      final t = l[i];
      l[i] = l[j];
      l[j] = t;
    }
    return l;
  }
}

const playerColors = [Color(0xFFFF453A), Color(0xFF0A84FF), Color(0xFF30D158), Color(0xFFFFD60A), Color(0xFFBF5AF2), Color(0xFFFF9F0A), Color(0xFF64D2FF), Color(0xFFFF375F), Color(0xFFAC8E68), Color(0xFF8E8E93)];

int clampI(int v, int lo, int hi) => math.max(lo, math.min(hi, v));

int asInt(dynamic v, [int d = -1]) => v is num && v.isFinite ? v.toInt() : d;
double asNum(dynamic v, [double d = 0]) => v is num && v.isFinite ? v.toDouble() : d;
