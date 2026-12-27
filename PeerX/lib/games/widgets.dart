import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core.dart';

/// A square board in the middle of whatever room there is, with the status
/// line above and anything extra below.
class GameFrame extends StatelessWidget {
  final String status;
  final Widget board;
  final Widget? below;
  final double aspect;
  const GameFrame({super.key, required this.status, required this.board, this.below, this.aspect = 1});

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(padding: const EdgeInsets.all(10), child: Text(status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
        Expanded(child: Center(child: AspectRatio(aspectRatio: aspect, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: board)))),
        if (below != null) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: below),
      ]);
}

/// A board drawn with [paint]; taps come back as fractions of its size.
class PaintBoard extends StatelessWidget {
  final void Function(Canvas, Size) paint;
  final void Function(Offset at)? onTap;
  const PaintBoard({super.key, required this.paint, this.onTap});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: onTap == null
              ? null
              : (d) {
                  HapticFeedback.selectionClick();
                  onTap!(Offset((d.localPosition.dx / box.maxWidth).clamp(0.0, 0.999999), (d.localPosition.dy / box.maxHeight).clamp(0.0, 0.999999)));
                },
          child: CustomPaint(size: Size.infinite, painter: _Fn(paint)),
        );
      });
}

class _Fn extends CustomPainter {
  final void Function(Canvas, Size) fn;
  _Fn(this.fn);
  @override
  void paint(Canvas canvas, Size size) => fn(canvas, size);
  @override
  bool shouldRepaint(_Fn old) => true;
}

/// Text centred on a point (pieces, numbers, emoji).
void drawText(Canvas canvas, String text, Offset at, double size, {Color color = Colors.white, FontWeight weight = FontWeight.w800}) {
  final p = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1)), textDirection: TextDirection.ltr)..layout();
  p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
}

/// A round piece with a little light and shadow.
void drawPiece(Canvas canvas, Offset at, double r, Color color) {
  canvas.drawCircle(at + Offset(0, r * 0.12), r, Paint()..color = Colors.black38);
  canvas.drawCircle(at, r, Paint()..color = color);
  canvas.drawCircle(at - Offset(r * 0.28, r * 0.3), r * 0.28, Paint()..color = Colors.white.withValues(alpha: 0.28));
  canvas.drawCircle(at, r * 0.72, Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * 0.07
    ..color = Colors.black.withValues(alpha: 0.18));
}

Widget gameButton(String label, VoidCallback? onTap, {Color color = const Color(0xFF30D158)}) => FilledButton(
      onPressed: onTap == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              onTap();
            },
      style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.black, disabledBackgroundColor: Colors.white12, disabledForegroundColor: Colors.white38, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13), shape: const StadiumBorder()),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
    );

/// "Your turn", "Sam's turn", "You win".
String turnLine(GameCtx c, int turn) {
  final w = c.state.winners;
  if (w != null) {
    if (c.names.length == 1) return 'Finished';
    if (w.isEmpty) return 'Draw';
    if (w.contains(c.me)) return w.length == 1 ? 'You win!' : 'You share the win';
    return '${w.map((p) => c.name(p)).join(' and ')} won';
  }
  return turn == c.me ? 'Your turn' : "${c.name(turn)}'s turn";
}
