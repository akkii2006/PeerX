// Every picture the games use, drawn here: one icon per game, the chess pieces
// and the small symbols. All on a 100 by 100 square.
import 'dart:math' as math;
import 'package:flutter/material.dart';

const kindColors = {
  'Action': Color(0xFFE5484D),
  'Board': Color(0xFF3E63DD),
  'Aim': Color(0xFF2B9A66),
  'Guess': Color(0xFFD9730D),
  'Party': Color(0xFF8E4EC6),
};

/// A game's icon: a white drawing on its category's colour.
class GameIcon extends StatelessWidget {
  final String id, kind;
  final double size;
  const GameIcon(this.id, this.kind, {super.key, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final color = kindColors[kind] ?? const Color(0xFF636366);
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _IconPainter(id, color)));
  }
}

class _IconPainter extends CustomPainter {
  final String id;
  final Color color;
  _IconPainter(this.id, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width * 0.24)), Paint()..color = color);
    canvas.scale(size.width / 100);
    canvas.translate(12, 12);
    canvas.scale(0.76);
    paintGame(canvas, id, color);
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.id != id || old.color != color;
}

Paint _fill([Color c = Colors.white]) => Paint()
  ..color = c
  ..isAntiAlias = true;
Paint _line([double w = 7, Color c = Colors.white]) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..isAntiAlias = true;

Path _poly(List<double> p, {bool close = true}) {
  final path = Path()..moveTo(p[0], p[1]);
  for (var i = 2; i < p.length; i += 2) {
    path.lineTo(p[i], p[i + 1]);
  }
  if (close) path.close();
  return path;
}

RRect _rr(double l, double t, double w, double h, [double r = 6]) => RRect.fromRectAndRadius(Rect.fromLTWH(l, t, w, h), Radius.circular(r));

/// The white drawing for a game. [bg] cuts holes back to the background.
void paintGame(Canvas c, String id, Color bg) {
  void dot(double x, double y, double r, [Color col = Colors.white]) => c.drawCircle(Offset(x, y), r, _fill(col));
  void ring(double x, double y, double r, [double w = 7]) => c.drawCircle(Offset(x, y), r, _line(w));
  void seg(double x1, double y1, double x2, double y2, [double w = 7, Color col = Colors.white]) => c.drawLine(Offset(x1, y1), Offset(x2, y2), _line(w, col));
  switch (id) {
    case 'chess':
      paintPiece(c, 'n', const Rect.fromLTWH(0, 0, 100, 100), Colors.white, bg);
    case 'checkers':
      for (final y in [66.0, 44.0]) {
        c.drawOval(Rect.fromLTWH(14, y, 72, 28), _fill());
        c.drawArc(Rect.fromLTWH(14, y, 72, 28), 0, math.pi, false, _line(4, bg));
      }
      paintCrown(c, const Rect.fromLTWH(30, 6, 40, 30), Colors.white);
    case 'reversi':
      c.drawCircle(const Offset(36, 36), 30, _fill());
      c.drawCircle(const Offset(64, 64), 32, _fill(bg));
      ring(64, 64, 28);
    case 'ludo':
      c.drawRRect(_rr(8, 8, 84, 84, 18), _fill());
      for (final (x, y) in const [(30, 30), (70, 30), (30, 70), (70, 70), (50, 50)]) {
        dot(x.toDouble(), y.toDouble(), 8.5, bg);
      }
    case 'snakes':
      c.drawPath(Path()
        ..moveTo(72, 14)
        ..cubicTo(20, 8, 24, 42, 52, 46)
        ..cubicTo(90, 52, 84, 90, 22, 88), _line(13));
      dot(74, 15, 11);
      dot(77, 12, 3, bg);
    case 'ttt':
      for (final v in [35.0, 65.0]) {
        seg(v, 6, v, 94);
        seg(6, v, 94, v);
      }
      seg(12, 12, 24, 24, 6);
      seg(24, 12, 12, 24, 6);
      ring(50, 50, 8, 5);
    case 'connect4':
      c.drawRRect(_rr(4, 14, 92, 72, 14), _fill());
      for (var y = 0; y < 3; y++) {
        for (var x = 0; x < 4; x++) {
          final on = x == y || (x == 0 && y == 2);
          dot(19 + x * 20.6, 30 + y * 20.0, 7.5, on ? bg : bg.withValues(alpha: 0.35));
        }
      }
    case 'dots':
      seg(20, 20, 80, 20);
      seg(80, 20, 80, 80);
      seg(20, 20, 20, 50);
      c.drawRect(const Rect.fromLTWH(56, 26, 18, 18), _fill(Colors.white54));
      for (final x in [20.0, 50.0, 80.0]) {
        for (final y in [20.0, 50.0, 80.0]) {
          dot(x, y, 8);
        }
      }
    case 'battleship':
      c.drawPath(_poly([4, 60, 96, 60, 82, 82, 18, 82]), _fill());
      c.drawRRect(_rr(32, 40, 36, 20, 3), _fill());
      c.drawRRect(_rr(44, 24, 12, 18, 2), _fill());
      seg(50, 8, 50, 24, 5);
      c.drawPath(Path()
        ..moveTo(4, 92)
        ..quadraticBezierTo(16, 86, 28, 92)
        ..quadraticBezierTo(40, 98, 52, 92)
        ..quadraticBezierTo(64, 86, 76, 92)
        ..quadraticBezierTo(86, 97, 96, 92), _line(5));
    case 'carrom':
      c.drawRRect(_rr(6, 6, 88, 88, 14), _line(8));
      for (final x in [20.0, 80.0]) {
        for (final y in [20.0, 80.0]) {
          dot(x, y, 7);
        }
      }
      ring(50, 50, 17, 5);
      dot(50, 50, 7);
    case 'pool':
      dot(50, 50, 44);
      dot(50, 50, 24, bg);
      ring(50, 42, 8, 5);
      ring(50, 59, 9.5, 5);
    case 'archery':
      ring(46, 54, 36);
      ring(46, 54, 17);
      seg(46, 54, 86, 14, 6);
      c.drawPath(_poly([46, 54, 49, 40, 60, 51]), _fill());
      seg(80, 20, 80, 6, 5);
      seg(80, 20, 94, 20, 5);
    case 'hoops':
      ring(50, 50, 43);
      seg(50, 8, 50, 92, 5);
      seg(8, 50, 92, 50, 5);
      c.drawPath(Path()
        ..moveTo(19, 20)
        ..quadraticBezierTo(46, 50, 19, 80), _line(5));
      c.drawPath(Path()
        ..moveTo(81, 20)
        ..quadraticBezierTo(54, 50, 81, 80), _line(5));
    case 'darts':
      seg(14, 86, 60, 40, 8);
      c.drawPath(_poly([52, 34, 66, 48, 82, 32, 68, 18]), _fill());
      c.drawPath(_poly([68, 18, 76, 4, 80, 20, 96, 24, 82, 32]), _fill());
      c.drawPath(_poly([6, 94, 14, 78, 22, 86]), _fill());
    case 'country':
      ring(50, 50, 43, 6);
      c.drawOval(const Rect.fromLTWH(30, 7, 40, 86), _line(5));
      seg(8, 50, 92, 50, 5);
      seg(16, 28, 84, 28, 5);
      seg(16, 72, 84, 72, 5);
    case 'city':
      c.drawPath(_poly([6, 92, 6, 52, 30, 52, 30, 20, 56, 20, 56, 40, 72, 40, 72, 30, 94, 30, 94, 92]), _fill());
      seg(43, 8, 43, 20, 5);
      for (final (x, y) in const [(14, 62), (14, 74), (38, 32), (38, 46), (38, 60), (38, 74), (62, 52), (62, 66), (80, 42), (80, 56), (80, 70)]) {
        c.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 9, 7), _fill(bg));
      }
    case 'flag':
      seg(18, 8, 18, 94, 8);
      c.drawPath(Path()
        ..moveTo(22, 14)
        ..cubicTo(44, 2, 60, 28, 88, 16)
        ..lineTo(88, 56)
        ..cubicTo(60, 68, 44, 42, 22, 54)
        ..close(), _fill());
    case 'quiz':
      // A sheet with ticks.
      c.drawRRect(_rr(18, 8, 64, 84, 10), _fill());
      for (final y in [30.0, 52.0, 74.0]) {
        c.drawPath(_poly([28, y, 33, y + 6, 42, y - 6], close: false), _line(5, bg));
        seg(52, y, 72, y, 6, bg);
      }
    case 'trivia':
      c.drawPath(Path()
        ..moveTo(30, 32)
        ..cubicTo(30, 2, 72, 2, 72, 32)
        ..cubicTo(72, 50, 50, 48, 50, 66), _line(13));
      dot(50, 88, 8.5);
    case 'word':
      for (var i = 0; i < 3; i++) {
        c.drawRRect(_rr(3 + i * 33.0, 34, 28, 32, 6), i == 1 ? _line(5) : _fill());
      }
      c.drawPath(_poly([10, 59, 17, 41, 24, 59], close: false), _line(4.5, bg));
      c.drawPath(_poly([76, 41, 83, 59, 90, 41], close: false), _line(4.5, bg));
    case 'memory':
      c.save();
      c.translate(36, 52);
      c.rotate(-0.18);
      c.drawRRect(_rr(-24, -34, 46, 66, 8), _fill(Colors.white60));
      c.restore();
      c.drawRRect(_rr(42, 20, 48, 68, 8), _fill());
      paintSymbol(c, 0, const Offset(66, 54), 15, bg);
    case 'draw':
      c.drawPath(_poly([16, 66, 64, 18, 82, 36, 34, 84]), _fill());
      c.drawPath(_poly([70, 12, 78, 6, 94, 22, 88, 30]), _fill());
      c.drawPath(_poly([13, 72, 28, 87, 6, 94]), _fill());
      c.drawPath(Path()
        ..moveTo(46, 92)
        ..quadraticBezierTo(62, 76, 74, 88)
        ..quadraticBezierTo(84, 96, 94, 84), _line(5));
    case 'lastcard':
      for (final (a, x) in const [(-0.32, 30.0), (0.0, 50.0), (0.32, 70.0)]) {
        c.save();
        c.translate(x, 52 + (a == 0 ? -4 : 4));
        c.rotate(a);
        c.drawRRect(_rr(-19, -30, 38, 60, 7), _fill());
        c.drawRRect(_rr(-19, -30, 38, 60, 7), _line(4, bg));
        c.restore();
      }
      paintSymbol(c, 1, const Offset(50, 48), 13, bg);
    case 'mafia':
      c.drawPath(_poly([24, 48, 32, 10, 50, 18, 68, 10, 76, 48]), _fill());
      c.drawRRect(_rr(6, 46, 88, 11, 5), _fill());
      ring(32, 76, 12, 6);
      ring(68, 76, 12, 6);
      seg(44, 74, 56, 74, 5);
    case 'jetpack':
      dot(56, 18, 12);
      c.drawRRect(_rr(46, 32, 24, 32, 10), _fill());
      c.drawRRect(_rr(28, 30, 15, 36, 7), _fill());
      seg(52, 62, 46, 90, 9);
      seg(66, 62, 76, 86, 9);
      seg(66, 40, 90, 46, 8);
      c.drawPath(_poly([28, 70, 43, 70, 34, 96]), _fill());
    case 'tank':
      c.drawRRect(_rr(6, 62, 88, 26, 13), _fill());
      for (final x in [22.0, 41.0, 60.0, 79.0]) {
        dot(x, 75, 6, bg);
      }
      c.drawRRect(_rr(18, 44, 60, 20, 5), _fill());
      c.drawRRect(_rr(28, 24, 34, 22, 9), _fill());
      seg(58, 33, 94, 33, 8);
    case 'quickdraw':
      c.drawPath(Path()
        ..moveTo(58, 4)
        ..lineTo(18, 56)
        ..lineTo(46, 56)
        ..lineTo(38, 96)
        ..lineTo(84, 40)
        ..lineTo(54, 40)
        ..close(), _fill());
    case 'racing':
      seg(14, 6, 14, 94, 8);
      c.drawRRect(_rr(18, 12, 76, 52, 3), _fill());
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 6; x++) {
          if ((x + y).isOdd) c.drawRect(Rect.fromLTWH(20 + x * 12.0, 14 + y * 12.0, 12, 12), _fill(bg));
        }
      }
    case 'airhockey':
      c.drawOval(const Rect.fromLTWH(8, 46, 62, 34), _fill());
      c.drawRRect(_rr(28, 26, 22, 34, 9), _fill());
      c.drawOval(const Rect.fromLTWH(8, 46, 62, 34), _line(3, bg));
      dot(80, 28, 13);
    case 'tabletennis':
      c.save();
      c.translate(42, 42);
      c.rotate(-math.pi / 4);
      c.drawOval(const Rect.fromLTWH(-30, -34, 60, 66), _fill());
      c.drawRRect(_rr(-8, 26, 16, 34, 6), _fill());
      c.restore();
      dot(80, 76, 11);
    default:
      dot(50, 50, 30);
  }
}

// ── Chess pieces ────────────────────────────────────────────────────────────

/// A chess piece ([kind] one of kqrbnp) filling [box], in [fill] with [edge].
void paintPiece(Canvas canvas, String kind, Rect box, Color fill, Color edge) {
  canvas.save();
  canvas.translate(box.left, box.top);
  canvas.scale(box.width / 100, box.height / 100);
  final path = _piecePath(kind);
  canvas.drawPath(path, _line(6, edge));
  canvas.drawPath(path, _fill(fill));
  final mark = _line(3.5, edge);
  canvas.drawLine(const Offset(30, 77), const Offset(70, 77), mark);
  if (kind == 'b') canvas.drawLine(const Offset(58, 24), const Offset(46, 40), mark);
  if (kind == 'n') canvas.drawCircle(const Offset(47, 31), 3.6, _fill(edge));
  canvas.restore();
}

Path _piecePath(String kind) {
  // The same foot under every piece.
  final foot = Path()
    ..addRRect(_rr(22, 80, 56, 12, 4))
    ..addPath(_poly([28, 81, 32, 71, 68, 71, 72, 81]), Offset.zero);
  final Path top;
  switch (kind) {
    case 'p':
      top = Path()
        ..addOval(Rect.fromCircle(center: const Offset(50, 30), radius: 13))
        ..addRRect(_rr(36, 41, 28, 8, 4))
        ..addPath(_poly([43, 48, 57, 48, 66, 72, 34, 72]), Offset.zero);
    case 'r':
      top = _poly([28, 16, 38, 16, 38, 24, 45, 24, 45, 16, 55, 16, 55, 24, 62, 24, 62, 16, 72, 16, 72, 36, 64, 41, 67, 72, 33, 72, 36, 41, 28, 36]);
    case 'n':
      top = Path()
        ..moveTo(34, 72)
        ..cubicTo(34, 58, 44, 54, 50, 46)
        ..cubicTo(44, 48, 38, 52, 32, 52)
        ..cubicTo(24, 54, 20, 48, 22, 43)
        ..cubicTo(26, 38, 34, 30, 40, 22)
        ..lineTo(44, 10)
        ..lineTo(51, 19)
        ..cubicTo(68, 20, 76, 36, 74, 52)
        ..cubicTo(73, 62, 68, 66, 68, 72)
        ..close();
    case 'b':
      top = Path()
        ..addOval(Rect.fromCircle(center: const Offset(50, 11), radius: 5.5))
        ..addPath(
            Path()
              ..moveTo(50, 16)
              ..cubicTo(72, 30, 70, 50, 60, 57)
              ..lineTo(40, 57)
              ..cubicTo(30, 50, 28, 30, 50, 16)
              ..close(),
            Offset.zero)
        ..addRRect(_rr(36, 55, 28, 8, 4))
        ..addPath(_poly([42, 62, 58, 62, 64, 72, 36, 72]), Offset.zero);
    case 'q':
      top = Path()..addPath(_poly([30, 62, 18, 26, 34, 42, 39, 19, 50, 40, 61, 19, 66, 42, 82, 26, 70, 62, 66, 72, 34, 72]), Offset.zero);
      for (final o in const [Offset(18, 23), Offset(39, 15), Offset(61, 15), Offset(82, 23)]) {
        top.addOval(Rect.fromCircle(center: o, radius: 5.5));
      }
    default: // the king
      top = Path()
        ..addPath(_poly([46, 5, 54, 5, 54, 12, 62, 12, 62, 20, 54, 20, 54, 31, 46, 31, 46, 20, 38, 20, 38, 12, 46, 12]), Offset.zero)
        ..addPath(
            Path()
              ..moveTo(34, 72)
              ..cubicTo(12, 50, 22, 30, 40, 32)
              ..cubicTo(46, 32, 49, 36, 50, 40)
              ..cubicTo(51, 36, 54, 32, 60, 32)
              ..cubicTo(78, 30, 88, 50, 66, 72)
              ..close(),
            Offset.zero);
  }
  return Path.combine(PathOperation.union, Path.combine(PathOperation.union, foot, top), Path());
}

/// A piece as a widget, for choosing what a pawn becomes.
class PieceIcon extends StatelessWidget {
  final String kind;
  final double size;
  const PieceIcon(this.kind, {super.key, this.size = 44});
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: _PiecePainter(kind)));
}

class _PiecePainter extends CustomPainter {
  final String kind;
  _PiecePainter(this.kind);
  @override
  void paint(Canvas canvas, Size size) => paintPiece(canvas, kind, Offset.zero & size, const Color(0xFFF2F2F7), const Color(0xFF1C1C1E));
  @override
  bool shouldRepaint(_PiecePainter old) => old.kind != kind;
}

// ── Small symbols ───────────────────────────────────────────────────────────

void paintCrown(Canvas canvas, Rect r, Color color) {
  Offset at(double x, double y) => Offset(r.left + x * r.width, r.top + y * r.height);
  final path = Path()..addPolygon([at(0.08, 0.9), at(0, 0.15), at(0.3, 0.5), at(0.5, 0), at(0.7, 0.5), at(1, 0.15), at(0.92, 0.9)], true);
  canvas.drawPath(path, _fill(color));
}

const symbolCount = 18;
const _symbolColors = [Color(0xFFE5484D), Color(0xFF3E63DD), Color(0xFF2B9A66), Color(0xFFD9730D), Color(0xFF8E4EC6), Color(0xFF0E7C86)];

/// The colour a memory card's symbol is drawn in.
Color symbolColor(int i) => _symbolColors[i % _symbolColors.length];

/// One of [symbolCount] clearly different shapes, centred on [at].
void paintSymbol(Canvas canvas, int i, Offset at, double r, Color color) {
  final fill = _fill(color), line = _line(r * 0.32, color);
  Path ngon(int n, double rr, [double turn = -math.pi / 2]) => Path()..addPolygon([for (var k = 0; k < n; k++) at + Offset(math.cos(turn + k * math.pi * 2 / n), math.sin(turn + k * math.pi * 2 / n)) * rr], true);
  Path star(int n, double inner) => Path()..addPolygon([for (var k = 0; k < n * 2; k++) at + Offset(math.cos(-math.pi / 2 + k * math.pi / n), math.sin(-math.pi / 2 + k * math.pi / n)) * (k.isEven ? r : r * inner)], true);
  switch (i % symbolCount) {
    case 0:
      canvas.drawPath(star(5, 0.45), fill);
    case 1:
      canvas.drawPath(
          Path()
            ..moveTo(at.dx, at.dy + r * 0.85)
            ..cubicTo(at.dx - r * 1.5, at.dy - r * 0.15, at.dx - r * 0.7, at.dy - r * 1.15, at.dx, at.dy - r * 0.4)
            ..cubicTo(at.dx + r * 0.7, at.dy - r * 1.15, at.dx + r * 1.5, at.dy - r * 0.15, at.dx, at.dy + r * 0.85)
            ..close(),
          fill);
    case 2:
      canvas.drawCircle(at, r * 0.85, fill);
    case 3:
      canvas.drawRect(Rect.fromCircle(center: at, radius: r * 0.72), fill);
    case 4:
      canvas.drawPath(ngon(3, r), fill);
    case 5:
      canvas.drawPath(ngon(4, r), fill);
    case 6:
      canvas.drawPath(ngon(6, r), fill);
    case 7:
      canvas.drawCircle(at, r * 0.7, line);
    case 8:
      canvas.drawLine(at - Offset(r * 0.7, r * 0.7), at + Offset(r * 0.7, r * 0.7), line);
      canvas.drawLine(at + Offset(-r * 0.7, r * 0.7), at + Offset(r * 0.7, -r * 0.7), line);
    case 9:
      canvas.drawLine(at - Offset(0, r * 0.85), at + Offset(0, r * 0.85), line);
      canvas.drawLine(at - Offset(r * 0.85, 0), at + Offset(r * 0.85, 0), line);
    case 10:
      canvas.drawPath(Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: at, radius: r * 0.9)), Path()..addOval(Rect.fromCircle(center: at + Offset(r * 0.45, -r * 0.3), radius: r * 0.75))), fill);
    case 11:
      canvas.drawPath(star(12, 0.65), fill);
    case 12:
      canvas.drawPath(_poly([at.dx + r * 0.2, at.dy - r, at.dx - r * 0.65, at.dy + r * 0.15, at.dx, at.dy + r * 0.15, at.dx - r * 0.2, at.dy + r, at.dx + r * 0.65, at.dy - r * 0.15, at.dx, at.dy - r * 0.15]), fill);
    case 13:
      for (final d in const [Offset(0, -0.55), Offset(-0.55, 0.4), Offset(0.55, 0.4)]) {
        canvas.drawCircle(at + d * r, r * 0.42, fill);
      }
    case 14:
      for (final dy in [-0.55, 0.0, 0.55]) {
        canvas.drawLine(at + Offset(-r * 0.75, dy * r), at + Offset(r * 0.75, dy * r), line);
      }
    case 15:
      canvas.drawPath(ngon(3, r, math.pi / 2), line);
    case 16:
      canvas.drawCircle(at, r * 0.78, line);
      canvas.drawCircle(at, r * 0.25, fill);
    default:
      canvas.drawPath(ngon(5, r * 0.95), fill);
  }
}
