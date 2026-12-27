import 'package:flutter/material.dart';
import 'core.dart';
import 'icons.dart';
import 'widgets.dart';

// Squares 0..63, 0 is a8. Pieces: PNBRQK for white (player 0), pnbrqk black.

class Chess extends GameState {
  final List<String> b;
  int turn = 0;
  String castle; // rights still held, from KQkq
  int ep; // square that may be taken in passing, or -1
  int half = 0;
  List<int>? _winners;
  String result = '';
  List<int> last = const [];
  final _seen = <String, int>{};

  Chess([String board = 'rnbqkbnrpppppppp................................PPPPPPPPRNBQKBNR', this.castle = 'KQkq', this.ep = -1, this.turn = 0]) : b = board.split('');

  @override
  List<int>? get winners => _winners;
  @override
  bool canMove(int p) => p == turn;

  static int side(String c) => c == '.' ? -1 : (c == c.toUpperCase() ? 0 : 1);

  static const _knight = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)];
  static const _diag = [(1, 1), (1, -1), (-1, 1), (-1, -1)];
  static const _orth = [(1, 0), (-1, 0), (0, 1), (0, -1)];

  bool attacked(int sq, int by) {
    final x = sq % 8, y = sq ~/ 8;
    String at(int dx, int dy) {
      final nx = x + dx, ny = y + dy;
      return nx < 0 || ny < 0 || nx > 7 || ny > 7 ? '' : b[ny * 8 + nx];
    }

    bool mine(String c, String kinds) => c.isNotEmpty && side(c) == by && kinds.contains(c.toLowerCase());
    final back = by == 0 ? 1 : -1; // where an attacking pawn sits
    if (mine(at(-1, back), 'p') || mine(at(1, back), 'p')) return true;
    if (_knight.any((d) => mine(at(d.$1, d.$2), 'n'))) return true;
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        if ((dx != 0 || dy != 0) && mine(at(dx, dy), 'k')) return true;
      }
    }
    for (final (dirs, kinds) in [(_diag, 'bq'), (_orth, 'rq')]) {
      for (final (dx, dy) in dirs) {
        for (var i = 1; i < 8; i++) {
          final c = at(dx * i, dy * i);
          if (c.isEmpty) break;
          if (c == '.') continue;
          if (mine(c, kinds)) return true;
          break;
        }
      }
    }
    return false;
  }

  bool inCheck(int p) => attacked(b.indexOf(p == 0 ? 'K' : 'k'), 1 - p);

  Iterable<({int from, int to, String promo})> _pseudo(int p) sync* {
    for (var from = 0; from < 64; from++) {
      final c = b[from];
      if (side(c) != p) continue;
      final x = from % 8, y = from ~/ 8;
      final kind = c.toLowerCase();
      if (kind == 'p') {
        final d = p == 0 ? -1 : 1;
        Iterable<({int from, int to, String promo})> go(int to) sync* {
          if (to ~/ 8 == 0 || to ~/ 8 == 7) {
            for (final q in ['q', 'r', 'b', 'n']) {
              yield (from: from, to: to, promo: q);
            }
          } else {
            yield (from: from, to: to, promo: '');
          }
        }

        final ny = y + d;
        if (ny < 0 || ny > 7) continue;
        if (b[ny * 8 + x] == '.') {
          yield* go(ny * 8 + x);
          if (y == (p == 0 ? 6 : 1) && b[(y + 2 * d) * 8 + x] == '.') yield (from: from, to: (y + 2 * d) * 8 + x, promo: '');
        }
        for (final dx in [-1, 1]) {
          final nx = x + dx;
          if (nx < 0 || nx > 7) continue;
          final to = ny * 8 + nx;
          if (side(b[to]) == 1 - p || to == ep) yield* go(to);
        }
        continue;
      }
      final dirs = kind == 'n' ? _knight : (kind == 'b' ? _diag : (kind == 'r' ? _orth : [..._diag, ..._orth]));
      final slides = kind == 'b' || kind == 'r' || kind == 'q';
      for (final (dx, dy) in dirs) {
        for (var i = 1; i < 8; i++) {
          final nx = x + dx * i, ny = y + dy * i;
          if (nx < 0 || ny < 0 || nx > 7 || ny > 7 || side(b[ny * 8 + nx]) == p) break;
          yield (from: from, to: ny * 8 + nx, promo: '');
          if (!slides || b[ny * 8 + nx] != '.') break;
        }
      }
      if (kind == 'k') {
        final home = p == 0 ? 60 : 4;
        if (from == home && !inCheck(p)) {
          if (castle.contains(p == 0 ? 'K' : 'k') && b[home + 1] == '.' && b[home + 2] == '.' && !attacked(home + 1, 1 - p)) yield (from: from, to: home + 2, promo: '');
          if (castle.contains(p == 0 ? 'Q' : 'q') && b[home - 1] == '.' && b[home - 2] == '.' && b[home - 3] == '.' && !attacked(home - 1, 1 - p)) yield (from: from, to: home - 2, promo: '');
        }
      }
    }
  }

  void _make(({int from, int to, String promo}) m) {
    final c = b[m.from], p = side(c), kind = c.toLowerCase();
    final taken = b[m.to] != '.';
    if (kind == 'p' && m.to == ep) b[m.to + (p == 0 ? 8 : -8)] = '.';
    b[m.to] = m.promo.isEmpty ? c : (p == 0 ? m.promo.toUpperCase() : m.promo);
    b[m.from] = '.';
    if (kind == 'k' && (m.to - m.from).abs() == 2) {
      final rookFrom = m.to > m.from ? m.from + 3 : m.from - 4, rookTo = (m.from + m.to) ~/ 2;
      b[rookTo] = b[rookFrom];
      b[rookFrom] = '.';
    }
    ep = kind == 'p' && (m.to - m.from).abs() == 16 ? (m.from + m.to) ~/ 2 : -1;
    for (final (sq, right) in const [(60, 'KQ'), (4, 'kq'), (63, 'K'), (56, 'Q'), (7, 'k'), (0, 'q')]) {
      if (m.from == sq || m.to == sq) {
        for (final r in right.split('')) {
          castle = castle.replaceAll(r, '');
        }
      }
    }
    half = taken || kind == 'p' ? 0 : half + 1;
    turn = 1 - turn;
  }

  Chess _copy() => Chess(b.join(), castle, ep, turn)..half = half;
  Chess copy() => _copy()
    .._winners = _winners
    .._seen.addAll(_seen);

  /// Every move that doesn't leave my own king in check.
  List<({int from, int to, String promo})> legal() {
    final p = turn;
    return [for (final m in _pseudo(p)) if (!(_copy().._make(m)).inCheck(p)) m];
  }

  /// Positions reached after [depth] moves (the standard rules check).
  int perft(int depth) {
    if (depth == 0) return 1;
    var n = 0;
    for (final m in legal()) {
      n += (_copy().._make(m)).perft(depth - 1);
    }
    return n;
  }

  @override
  bool apply(int p, Map<String, dynamic> m) {
    if (_winners != null || p != turn) return false;
    final from = asInt(m['f']), to = asInt(m['t']);
    final promo = '${m['q'] ?? ''}';
    final mv = legal().where((x) => x.from == from && x.to == to && (x.promo.isEmpty || x.promo == (promo.isEmpty ? 'q' : promo))).firstOrNull;
    if (mv == null) return false;
    _make(mv);
    last = [from, to];
    final key = '${b.join()}$turn$castle$ep';
    _seen[key] = (_seen[key] ?? 0) + 1;
    final minor = b.where((c) => c != '.' && c.toLowerCase() != 'k').toList();
    if (legal().isEmpty) {
      if (inCheck(turn)) {
        _winners = [p];
        result = 'Checkmate';
      } else {
        _winners = [];
        result = 'Stalemate';
      }
    } else if (half >= 100 || _seen[key]! >= 3 || minor.isEmpty || (minor.length == 1 && 'bn'.contains(minor.first.toLowerCase()))) {
      _winners = [];
      result = 'Draw';
    }
    return true;
  }
}

class ChessView extends StatefulWidget {
  final GameCtx<GameState> c;
  const ChessView(this.c, {super.key});
  @override
  State<ChessView> createState() => _ChessViewState();
}

class _ChessViewState extends State<ChessView> {
  int _from = -1;

  Future<void> _tap(Offset at) async {
    final c = widget.c, g = c.state as Chess;
    if (!c.myTurn) return;
    var sq = (at.dy * 8).floor() * 8 + (at.dx * 8).floor();
    if (c.me == 1) sq = 63 - sq;
    final moves = g.legal().where((m) => m.from == _from && m.to == sq).toList();
    if (moves.isEmpty) {
      setState(() => _from = Chess.side(g.b[sq]) == c.me ? sq : -1);
      return;
    }
    final from = _from;
    setState(() => _from = -1);
    var promo = '';
    if (moves.first.promo.isNotEmpty) {
      promo = await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(title: const Text('Promote to'), children: [
              for (final q in ['q', 'r', 'b', 'n']) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, q), child: Center(child: PieceIcon(q))),
            ]),
          ) ??
          'q';
    }
    c.move({'f': from, 't': sq, if (promo.isNotEmpty) 'q': promo});
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, g = c.state as Chess;
    final flip = c.me == 1;
    final targets = _from < 0 || !c.myTurn ? const <int>{} : {for (final m in g.legal()) if (m.from == _from) m.to};
    final check = g.winners == null && g.inCheck(g.turn);
    return GameFrame(
      status: '${g.result.isEmpty ? '' : '${g.result}. '}${turnLine(c, g.turn)}${check ? ' · Check' : ''}',
      board: PaintBoard(
        onTap: _tap,
        paint: (canvas, size) {
          final s = size.width / 8;
          for (var k = 0; k < 64; k++) {
            final i = flip ? 63 - k : k;
            final r = Rect.fromLTWH((k % 8) * s, (k ~/ 8) * s, s, s);
            canvas.drawRect(r, Paint()..color = (k % 8 + k ~/ 8).isOdd ? const Color(0xFF7B8E5A) : const Color(0xFFEEEED2));
            if (g.last.contains(i)) canvas.drawRect(r, Paint()..color = const Color(0x66FFD60A));
            if (i == _from) canvas.drawRect(r, Paint()..color = const Color(0x9930D158));
            if (check && g.b[i] == (g.turn == 0 ? 'K' : 'k')) canvas.drawRect(r, Paint()..color = const Color(0xAAFF453A));
            if (targets.contains(i)) canvas.drawCircle(r.center, s * (g.b[i] == '.' ? 0.14 : 0.46), Paint()..color = const Color(0x55000000));
            final piece = g.b[i];
            if (piece != '.') {
              final white = Chess.side(piece) == 0;
              paintPiece(canvas, piece.toLowerCase(), r.deflate(s * 0.04), white ? Colors.white : const Color(0xFF2B2B30), white ? const Color(0xFF2B2B30) : const Color(0xFFD9D9DE));
            }
          }
        },
      ),
    );
  }
}
