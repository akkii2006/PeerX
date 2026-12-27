import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../haptics.dart';

/// iPhone: slide a finger along a tab bar and a glassy bubble follows it from
/// tab to tab (a tick for each); lift it and that tab opens. Slide off the bar
/// and let go, and nothing changes. Taps work as before. Elsewhere it does
/// nothing and just shows [child].
class SlideSelect extends StatefulWidget {
  const SlideSelect({super.key, required this.itemKeys, required this.onSelect, required this.child, this.dark = false, this.enabled});

  /// One key per tab, on the widget that fills the tab's space.
  final List<GlobalKey> itemKeys;
  final ValueChanged<int> onSelect;
  final Widget child;
  /// The bar is dark: a lighter bubble.
  final bool dark;
  /// Defaults to on for iPhone only.
  final bool? enabled;

  static bool get onHere => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<SlideSelect> createState() => SlideSelectState();
}

class SlideSelectState extends State<SlideSelect> {
  int? _hover;
  bool _sliding = false;

  @visibleForTesting
  int? get hover => _hover;

  Rect? _rectOf(int i) {
    final me = context.findRenderObject() as RenderBox?;
    final box = widget.itemKeys[i].currentContext?.findRenderObject() as RenderBox?;
    if (me == null || box == null || !box.hasSize || !me.hasSize) return null;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: me);
    return topLeft & box.size;
  }

  int? _indexAt(Offset p) {
    final me = context.findRenderObject() as RenderBox?;
    if (me == null) return null;
    // Well above or below the bar: off it.
    if (p.dy < -36 || p.dy > me.size.height + 36) return null;
    for (var i = 0; i < widget.itemKeys.length; i++) {
      final r = _rectOf(i);
      if (r != null && p.dx >= r.left && p.dx <= r.right) return i;
    }
    return null;
  }

  void _move(Offset p) {
    final i = _indexAt(p);
    if (i != _hover) {
      if (i != null) Haptics.tick();
      setState(() => _hover = i);
    }
  }

  void _end() {
    final i = _hover;
    setState(() {
      _sliding = false;
      _hover = null;
    });
    if (i != null) widget.onSelect(i);
  }

  void _cancel() => setState(() {
        _sliding = false;
        _hover = null;
      });

  @override
  Widget build(BuildContext context) {
    if (!(widget.enabled ?? SlideSelect.onHere)) return widget.child;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final r = _sliding && _hover != null ? _rectOf(_hover!) : null;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (d) {
        _sliding = true;
        _move(d.localPosition);
      },
      onHorizontalDragUpdate: (d) => _move(d.localPosition),
      onHorizontalDragEnd: (_) => _end(),
      onHorizontalDragCancel: _cancel,
      child: Stack(clipBehavior: Clip.none, children: [
        if (r != null)
          AnimatedPositioned(
            key: const ValueKey('slide-bubble'),
            duration: still ? Duration.zero : const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            left: r.left + 4,
            top: r.top + 3,
            width: r.width - 8,
            height: r.height - 6,
            child: IgnorePointer(
              child: AnimatedScale(
                scale: 1.06,
                duration: still ? Duration.zero : const Duration(milliseconds: 160),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: widget.dark ? Colors.white.withValues(alpha: 0.16) : Colors.black.withValues(alpha: 0.07),
                    border: Border.all(color: Colors.white.withValues(alpha: widget.dark ? 0.28 : 0.6), width: 0.8),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 3))],
                  ),
                ),
              ),
            ),
          ),
        widget.child,
      ]),
    );
  }
}
