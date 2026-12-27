import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'core.dart';
import 'rt.dart';
import 'widgets.dart';

/// Racing by turns: everyone drives the same track once, against the ghosts
/// of those who went before. Quickest three laps wins.
class RaceTurns extends GameState {
  final int players, seed;
  final times = <int, int>{}; // ms
  final paths = <int, List<int>>{}; // where they were, every fifth of a second
  /// My best run so far, when racing alone.
  List<int> ghost = const [];
  List<int>? _winners;
  RaceTurns(this.players, this.seed);

  @override
  List<int>? get winners => _winners;
  int get turn => times.length;
  @override
  bool canMove(int p) => _winners == null && p == turn;

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final t = asInt(m['t']);
    final path = (m['path'] as List).map((e) => asInt(e, 0)).toList();
    if (t < 1000 || t > 600000 || path.length > 2400 || path.length.isOdd) return false;
    times[p] = t;
    paths[p] = path;
    if (times.length == players) {
      final best = times.values.reduce((a, b) => a < b ? a : b);
      _winners = [for (final e in times.entries) if (e.value == best) e.key];
    }
    return true;
  }
}

class RaceView extends StatefulWidget {
  final GameCtx<GameState> c;
  const RaceView(this.c, {super.key});
  @override
  State<RaceView> createState() => _RaceViewState();
}

class _RaceViewState extends State<RaceView> with SingleTickerProviderStateMixin {
  RaceTurns get g => widget.c.state as RaceTurns;
  Racing? _sim;
  final _path = <int>[];
  Duration _last = Duration.zero;
  double _steer = 0;
  bool _gas = false;
  late final Ticker _ticker = createTicker((now) {
    final sim = _sim;
    if (sim == null) return;
    var dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    dt = dt.clamp(0.0, 0.05);
    sim.input(0, {'s': _steer, 'g': _gas ? 1 : 0});
    sim.step(dt);
    if (sim.clock > 0 && sim.clock * 5 >= _path.length / 2 && _path.length < 2400) {
      _path.addAll([(sim.cars[0][0] * 1000).round(), (sim.cars[0][1] * 1000).round()]);
    }
    if (sim.done.containsKey(0)) {
      _ticker.stop();
      final t = (sim.done[0]! * 1000).round();
      _sim = null;
      widget.c.move({'t': t, 'path': [..._path]});
    }
    setState(() {});
  });

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _go() {
    setState(() {
      _sim = Racing(1, g.seed);
      _path.clear();
      _last = Duration.zero;
    });
    _ticker.start();
  }

  List<Offset> _ghosts(double clock) {
    final i = (clock * 5).floor().clamp(0, 1 << 20) * 2;
    return [for (final p in [...g.paths.values, g.ghost]) if (p.length > 1) Offset(p[i < p.length ? i : p.length - 2] / 1000, p[i < p.length ? i + 1 : p.length - 1] / 1000)];
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, sim = _sim;
    final results = [for (final e in g.times.entries) '${c.name(e.key)} ${(e.value / 1000).toStringAsFixed(1)}s'].join('   ');
    return Column(children: [
      Padding(padding: const EdgeInsets.all(8), child: Text(sim != null ? sim.status(0, (_) => 'You') : (g.winners != null ? turnLine(c, -1) : turnLine(c, g.turn)), style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
      if (results.isNotEmpty) Text(results, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 1 / Racing.h,
            child: CustomPaint(size: Size.infinite, painter: _P(sim ?? Racing(1, g.seed), sim == null ? const [] : _ghosts(sim.clock < 0 ? 0 : sim.clock))),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: sim != null ? DriveControls(onSteer: (s) => _steer = s, onGas: (v) => _gas = v) : (c.myTurn ? gameButton('Start my run', _go) : const SizedBox(height: 10)),
      ),
    ]);
  }
}

class _P extends CustomPainter {
  final Racing sim;
  final List<Offset> ghosts;
  _P(this.sim, this.ghosts);
  @override
  void paint(Canvas canvas, Size size) => sim.paint(canvas, size, 0, ghosts: ghosts);
  @override
  bool shouldRepaint(_P old) => true;
}
