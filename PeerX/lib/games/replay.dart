import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'core.dart';
import 'registry.dart';
import 'store.dart';

/// The game as it stood after [upTo] moves. Moves that make no sense are
/// skipped, so a damaged replay can't break anything.
GameState? replayState(GameResult r, int upTo) {
  final info = gamesById[r.game];
  if (info?.create == null || !replayable.contains(r.game)) return null;
  if (r.players.isEmpty || r.players.length > info!.maxPlayers) return null;
  try {
    final s = info.create!(r.players.length, r.seed);
    for (final (p, d) in r.moves.take(upTo)) {
      try {
        s.apply(p, d);
      } catch (_) {}
    }
    return s;
  } catch (_) {
    return null;
  }
}

/// Watching a shared game move by move.
class ReplayPage extends StatefulWidget {
  final GameResult result;
  const ReplayPage({super.key, required this.result});
  @override
  State<ReplayPage> createState() => _ReplayPageState();
}

class _ReplayPageState extends State<ReplayPage> {
  static const _speeds = [1.0, 2.0, 4.0, 0.5];
  late GameState? _state = replayState(widget.result, 0);
  int _at = 0, _speed = 0;
  Timer? _timer;

  GameResult get r => widget.result;
  bool get _playing => _timer != null;

  @override
  void initState() {
    super.initState();
    _play();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _play() {
    _timer?.cancel();
    if (_at >= r.moves.length) _go(0);
    // Table shots take a few seconds to roll out.
    final slow = r.game == 'carrom' || r.game == 'pool' ? 3200 : 900;
    _timer = Timer.periodic(Duration(milliseconds: (slow / _speeds[_speed]).round()), (_) {
      if (_at >= r.moves.length) return _pause();
      _go(_at + 1);
    });
    if (mounted) setState(() {});
  }

  void _pause() {
    _timer?.cancel();
    _timer = null;
    if (mounted) setState(() {});
  }

  void _go(int to) {
    final target = to.clamp(0, r.moves.length);
    if (target == _at + 1 && _state != null) {
      final (p, d) = r.moves[_at];
      try {
        _state!.apply(p, d);
      } catch (_) {}
    } else if (target != _at) {
      _state = replayState(r, target);
    }
    _at = target;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final info = gamesById[r.game];
    final state = _state;
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: Scaffold(
        backgroundColor: const Color(0xFF0E0E12),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0E0E12),
          foregroundColor: Colors.white,
          leading: IconButton(icon: const Icon(CupertinoIcons.xmark), onPressed: () => Navigator.pop(context)),
          title: Text(info?.name ?? r.name, style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: SafeArea(
          child: state == null || info?.view == null
              ? const Center(child: Text('This game can\'t be replayed', style: TextStyle(color: Colors.white54)))
              : Column(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(r.title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
                  // Watching only: nothing on the board can be touched.
                  Expanded(child: IgnorePointer(child: info!.view!(GameCtx<GameState>(state, -1, r.players, (_) {}, clock: false)))),
                  Slider(value: _at.toDouble(), min: 0, max: r.moves.isEmpty ? 1 : r.moves.length.toDouble(), activeColor: const Color(0xFF30D158), onChanged: (v) {
                    _pause();
                    _go(v.round());
                  }),
                  Text('Move $_at of ${r.moves.length}', style: const TextStyle(color: Colors.white38, fontSize: 12)),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(iconSize: 30, icon: const Icon(CupertinoIcons.backward_end_fill), onPressed: () {
                      _pause();
                      _go(_at - 1);
                    }),
                    IconButton(iconSize: 46, icon: Icon(_playing ? CupertinoIcons.pause_circle_fill : CupertinoIcons.play_circle_fill), onPressed: _playing ? _pause : _play),
                    IconButton(iconSize: 30, icon: const Icon(CupertinoIcons.forward_end_fill), onPressed: () {
                      _pause();
                      _go(_at + 1);
                    }),
                    TextButton(onPressed: () {
                      _speed = (_speed + 1) % _speeds.length;
                      if (_playing) {
                        _play();
                      } else {
                        setState(() {});
                      }
                    }, child: Text('${_speeds[_speed] == 0.5 ? '0.5' : _speeds[_speed].toInt()}x', style: const TextStyle(fontWeight: FontWeight.w800))),
                  ]),
                ]),
        ),
      ),
    );
  }
}
