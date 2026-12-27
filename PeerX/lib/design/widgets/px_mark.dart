import 'package:flutter/material.dart';

/// The PeerX Pay mark: a bold "PX". [size] is the height of the letters.
class PxMark extends StatelessWidget {
  final double size;
  final Color color;
  final String text;
  const PxMark({super.key, this.size = 20, this.color = Colors.white, this.text = 'PX'});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: color,
        fontFamily: 'Avenir Next',
        fontFamilyFallback: const ['Helvetica Neue', 'Roboto'],
        fontSize: size,
        fontWeight: FontWeight.w800,
        fontStyle: FontStyle.italic,
        letterSpacing: -size * 0.08,
        height: 1,
      ),
    );
  }
}

/// The mark on a coloured rounded square, sized like a settings row icon.
class PxMarkBadge extends StatelessWidget {
  final double box;
  final Color color;
  final bool circle;
  final String text;
  const PxMarkBadge({super.key, this.box = 30, this.color = const Color(0xFF30B455), this.circle = false, this.text = 'PX'});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: circle ? BoxShape.circle : BoxShape.rectangle, borderRadius: circle ? null : BorderRadius.circular(box * 0.23)),
      child: PxMark(size: box * 0.42, text: text),
    );
  }
}
