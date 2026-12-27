import 'package:flutter/widgets.dart';

/// Swiping down anywhere on screen puts the keyboard away. It only watches
/// touches, so it never gets in the way of scrolling or buttons.
class KeyboardSwipeDismiss extends StatefulWidget {
  final Widget child;
  const KeyboardSwipeDismiss({super.key, required this.child});
  @override
  State<KeyboardSwipeDismiss> createState() => _KeyboardSwipeDismissState();
}

class _KeyboardSwipeDismissState extends State<KeyboardSwipeDismiss> {
  final _moved = <int, double>{};

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _moved[e.pointer] = 0,
      onPointerMove: (e) {
        final m = _moved[e.pointer];
        if (m == null) return;
        // Downwards only; sideways drags (text selection) reset the count.
        final next = e.delta.dy > 0 && e.delta.dy.abs() > e.delta.dx.abs() ? m + e.delta.dy : 0.0;
        _moved[e.pointer] = next;
        if (next > 28 && MediaQuery.viewInsetsOf(context).bottom > 0) {
          _moved[e.pointer] = -1000000;
          FocusManager.instance.primaryFocus?.unfocus();
        }
      },
      onPointerUp: (e) => _moved.remove(e.pointer),
      onPointerCancel: (e) => _moved.remove(e.pointer),
      child: widget.child,
    );
  }
}
