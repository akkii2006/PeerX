import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../core/settings/app_prefs.dart';
import '../haptics.dart';
import '../tokens.dart';
import 'controls.dart';

/// An inset group of rows with rounded corners, like iOS Settings, with an
/// optional header above and footer below.
class PxSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;
  final EdgeInsets margin;
  const PxSection({super.key, this.header, this.footer, required this.children, this.margin = const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.section)});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text(header!, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppPrefs.instance.d('cardRadius')),
            // Lines only between rows that show: a row that's hidden (no
            // height) leaves no line behind.
            child: ColoredBox(color: c.cell, child: _Rows(color: c.separator, thickness: AppPrefs.instance.b('separators') ? 0.5 : 0, indent: 58, children: children)),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
              child: Text(footer!, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ),
        ],
      ),
    );
  }
}

class _Rows extends MultiChildRenderObjectWidget {
  final Color color;
  final double thickness, indent;
  const _Rows({required this.color, required this.thickness, required this.indent, required super.children});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRows(color, thickness, indent);
  @override
  void updateRenderObject(BuildContext context, _RenderRows r) {
    r
      ..color = color
      ..thickness = thickness
      ..indent = indent;
  }
}

class _RowsData extends ContainerBoxParentData<RenderBox> {}

class _RenderRows extends RenderBox with ContainerRenderObjectMixin<RenderBox, _RowsData>, RenderBoxContainerDefaultsMixin<RenderBox, _RowsData> {
  _RenderRows(this._color, this._thickness, this._indent);
  Color _color;
  double _thickness, _indent;
  set color(Color v) { if (v != _color) { _color = v; markNeedsPaint(); } }
  set thickness(double v) { if (v != _thickness) { _thickness = v; markNeedsLayout(); } }
  set indent(double v) { if (v != _indent) { _indent = v; markNeedsPaint(); } }
  final _lines = <double>[];

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowsData) child.parentData = _RowsData();
  }

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    var y = 0.0;
    var above = false;
    _lines.clear();
    var child = firstChild;
    while (child != null) {
      child.layout(BoxConstraints(minWidth: w, maxWidth: w), parentUsesSize: true);
      final d = child.parentData as _RowsData;
      final h = child.size.height;
      if (h > 0 && above) {
        _lines.add(y);
        y += _thickness;
      }
      d.offset = Offset(0, y);
      y += h;
      if (h > 0) above = true;
      child = d.nextSibling;
    }
    size = constraints.constrain(Size(w, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
    if (_thickness <= 0) return;
    final p = Paint()..color = _color;
    for (final y in _lines) {
      context.canvas.drawRect(Rect.fromLTWH(offset.dx + _indent, offset.dy + y, size.width - _indent, _thickness), p);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

/// The coloured square icon at the start of a settings row.
class PxRowIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const PxRowIcon(this.icon, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
        child: Icon(icon, color: Colors.white, size: 18),
      );
}

/// One row: optional icon, title, optional subtitle, and a trailing value,
/// switch or chevron.
class PxRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool destructive;
  final bool accentTitle;

  const PxRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.destructive = false,
    this.accentTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final titleColor = destructive ? c.destructive : (accentTitle ? c.accent : c.label);
    return _Highlight(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: const [40.0, 48.0, 58.0][AppPrefs.instance.i('rowSize')]),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s + 2),
          child: LayoutBuilder(builder: (context, box) => Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: Space.m + 2)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: PxType.body.copyWith(color: titleColor)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                      ),
                  ],
                ),
              ),
              if (value != null)
                Padding(
                  padding: const EdgeInsets.only(left: Space.s),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth.isFinite ? box.maxWidth * 0.6 : double.infinity),
                    child: Text(value!, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.secondaryLabel)),
                  ),
                ),
              if (trailing != null) Padding(padding: const EdgeInsets.only(left: Space.s), child: trailing!),
              if (chevron)
                Padding(
                  padding: const EdgeInsets.only(left: Space.s),
                  child: Icon(CupertinoIcons.chevron_forward, size: 17, color: c.tertiaryLabel),
                ),
            ],
          )),
        ),
      ),
    );
  }
}

/// A row with a switch.
class PxSwitchRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const PxSwitchRow({super.key, this.leading, required this.title, this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => PxRow(
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: PxSwitch(value: value, onChanged: onChanged),
      );
}

class _Highlight extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Highlight({required this.child, this.onTap});

  @override
  State<_Highlight> createState() => _HighlightState();
}

class _HighlightState extends State<_Highlight> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: () {
        Haptics.tap();
        widget.onTap!();
      },
      child: AnimatedContainer(
        duration: _down ? Duration.zero : Motion.fast,
        color: _down ? context.px.fill : Colors.transparent,
        child: widget.child,
      ),
    );
  }
}

/// Keeps text in a search field-like capsule (used on several screens).
class PxSearchField extends StatelessWidget {
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final String placeholder;
  final FocusNode? focusNode;
  final bool autofocus;
  const PxSearchField({super.key, this.controller, this.onChanged, this.placeholder = 'Search', this.focusNode, this.autofocus = false});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return CupertinoSearchTextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: onChanged,
      placeholder: placeholder,
      style: PxType.body.copyWith(color: c.label),
      placeholderStyle: PxType.body.copyWith(color: c.tertiaryLabel),
      backgroundColor: c.fill,
      itemColor: c.secondaryLabel,
      borderRadius: BorderRadius.circular(12),
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 9),
    );
  }
}
