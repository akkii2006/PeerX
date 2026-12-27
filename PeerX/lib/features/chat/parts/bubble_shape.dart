import 'package:flutter/material.dart';

/// A message bubble's outline: rounded, with the little curled tail at the
/// bottom corner on the last message of a run, like Messages.
class BubbleShape extends ShapeBorder {
  final bool mine;
  final bool tail;
  final double radius;
  const BubbleShape({required this.mine, required this.tail, this.radius = 18});

  static const tailWidth = 6.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    // Leave room on the tail side so the tail stays inside the widget.
    final body = mine
        ? Rect.fromLTRB(rect.left, rect.top, rect.right - tailWidth, rect.bottom)
        : Rect.fromLTRB(rect.left + tailWidth, rect.top, rect.right, rect.bottom);
    final r = Radius.circular(radius.clamp(0, body.height / 2));
    final path = Path()..addRRect(RRect.fromRectAndRadius(body, r));
    if (!tail) return path;

    final t = Path();
    if (mine) {
      final x = body.right, y = body.bottom;
      t
        ..moveTo(x - 10, y - 14)
        ..quadraticBezierTo(x - 1, y - 6, x + tailWidth, y)
        ..quadraticBezierTo(x - 4, y + 0.5, x - 14, y - 3)
        ..close();
    } else {
      final x = body.left, y = body.bottom;
      t
        ..moveTo(x + 10, y - 14)
        ..quadraticBezierTo(x + 1, y - 6, x - tailWidth, y)
        ..quadraticBezierTo(x + 4, y + 0.5, x + 14, y - 3)
        ..close();
    }
    return Path.combine(PathOperation.union, path, t);
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => BubbleShape(mine: mine, tail: tail, radius: radius * t);
}
