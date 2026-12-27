import 'package:flutter/material.dart';
import '../../../design/tokens.dart';
import 'bubble_shape.dart';

/// Three dots that bounce, in their bubble colour, while they type.
class TypingBubble extends StatefulWidget {
  final Color color;
  final Color dot;
  const TypingBubble({super.key, required this.color, required this.dot});

  @override
  State<TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<TypingBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: Space.xs, bottom: Space.xs),
        child: Container(
          decoration: ShapeDecoration(color: widget.color, shape: const BubbleShape(mine: false, tail: true, radius: 18)),
          padding: const EdgeInsets.fromLTRB(Space.l + BubbleShape.tailWidth, 13, Space.l, 13),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (i) {
                final t = ((_c.value - i * 0.16) % 1.0);
                final up = t < 0.4 ? Curves.easeOut.transform(t / 0.4) : (t < 0.8 ? 1 - Curves.easeIn.transform((t - 0.4) / 0.4) : 0.0);
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                  width: 8,
                  height: 8,
                  transform: Matrix4.translationValues(0, -4 * up, 0),
                  decoration: BoxDecoration(color: widget.dot.withOpacity(0.45 + 0.45 * up), shape: BoxShape.circle),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
