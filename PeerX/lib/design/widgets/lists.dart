import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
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
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(Padding(
          padding: const EdgeInsets.only(left: 58),
          child: Container(height: AppPrefs.instance.b('separators') ? 0.5 : 0, color: c.separator),
        ));
      }
    }
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text(header!.toUpperCase(), style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppPrefs.instance.d('cardRadius')),
            child: ColoredBox(color: c.cell, child: Column(children: rows)),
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
          child: Row(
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
                  child: Text(value!, style: PxType.body.copyWith(color: c.secondaryLabel)),
                ),
              if (trailing != null) Padding(padding: const EdgeInsets.only(left: Space.s), child: trailing!),
              if (chevron)
                Padding(
                  padding: const EdgeInsets.only(left: Space.s),
                  child: Icon(CupertinoIcons.chevron_forward, size: 17, color: c.tertiaryLabel),
                ),
            ],
          ),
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
