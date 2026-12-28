import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../haptics.dart';

/// Hold an item and drag: every item between it and the finger is picked
/// (lists and grids alike); drag back to unpick. Near the top or bottom
/// edge, the list scrolls by itself.
///
/// Give each item the key from [DragSelectKeys.of]; [order] is the items in
/// the order they're shown.
class DragSelect extends StatefulWidget {
  final DragSelectKeys keys;
  final List<String> order;
  final Set<String> picked;
  final ValueChanged<Set<String>> onChanged;
  final ScrollController scroll;
  final double bottomInset;
  final bool enabled;
  final Widget child;

  const DragSelect({
    super.key,
    required this.keys,
    required this.order,
    required this.picked,
    required this.onChanged,
    required this.scroll,
    required this.child,
    this.bottomInset = 0,
    this.enabled = true,
  });

  @override
  State<DragSelect> createState() => _DragSelectState();
}

/// The keys of the items, by id.
class DragSelectKeys {
  final _keys = <String, GlobalKey>{};
  GlobalKey of(String id) => _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'ds-$id'));
  void keepOnly(Iterable<String> ids) {
    final keep = ids.toSet();
    _keys.removeWhere((k, _) => !keep.contains(k));
  }

  String? at(Offset global) {
    for (final e in _keys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final o = box.localToGlobal(Offset.zero);
      if ((o & box.size).contains(global)) return e.key;
    }
    return null;
  }
}

class _DragSelectState extends State<DragSelect> {
  final _box = GlobalKey();
  String? _anchor;
  Set<String> _base = {};
  Offset? _at;
  Timer? _edge;

  @override
  void dispose() {
    _edge?.cancel();
    super.dispose();
  }

  void _start(LongPressStartDetails d) {
    final id = widget.keys.at(d.globalPosition);
    if (id == null) return;
    Haptics.lift();
    _anchor = id;
    _base = {...widget.picked};
    _at = d.globalPosition;
    widget.onChanged({...widget.picked, id});
  }

  void _move(LongPressMoveUpdateDetails d) {
    if (_anchor == null) return;
    _at = d.globalPosition;
    _apply();
    _edgeScroll();
  }

  void _end([Object? _]) {
    _anchor = null;
    _edge?.cancel();
    _edge = null;
  }

  void _apply() {
    final at = _at, anchor = _anchor;
    if (at == null || anchor == null) return;
    final id = widget.keys.at(at);
    if (id == null) return;
    final a = widget.order.indexOf(anchor), b = widget.order.indexOf(id);
    if (a < 0 || b < 0) return;
    final next = {..._base, ...widget.order.sublist(math.min(a, b), math.max(a, b) + 1)};
    if (next.length != widget.picked.length || !next.containsAll(widget.picked)) {
      Haptics.tick();
      widget.onChanged(next);
    }
  }

  void _edgeScroll() {
    final box = _box.currentContext?.findRenderObject() as RenderBox?;
    final at = _at;
    if (box == null || at == null || !widget.scroll.hasClients) return;
    final top = box.localToGlobal(Offset.zero).dy, bottom = top + box.size.height;
    const zone = 70.0;
    final dir = at.dy < top + zone ? -1 : (at.dy > bottom - zone - widget.bottomInset ? 1 : 0);
    if (dir == 0) {
      _edge?.cancel();
      _edge = null;
      return;
    }
    _edge ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!widget.scroll.hasClients) return;
      final p = widget.scroll.position;
      final next = (p.pixels + dir * 9).clamp(p.minScrollExtent, p.maxScrollExtent);
      if (next == p.pixels) return;
      widget.scroll.jumpTo(next);
      _apply();
    });
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: _box,
        onLongPressStart: widget.enabled ? _start : null,
        onLongPressMoveUpdate: widget.enabled ? _move : null,
        onLongPressEnd: widget.enabled ? _end : null,
        onLongPressCancel: widget.enabled ? _end : null,
        child: widget.child,
      );
}
