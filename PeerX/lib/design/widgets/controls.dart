import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../haptics.dart';
import '../tokens.dart';

/// Shrinks a little under your finger and springs back, with a light tap.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.96, this.haptic = true});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) Haptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: _down ? const Duration(milliseconds: 90) : Motion.normal,
        curve: _down ? Curves.easeOut : Curves.elasticOut,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: Motion.fast,
          child: widget.child,
        ),
      ),
    );
  }
}

enum PxButtonStyle { filled, tinted, plain, destructive }

/// A capsule button.
class PxButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final PxButtonStyle style;
  final bool expand;
  final bool busy;

  const PxButton(this.label, {super.key, this.icon, this.onPressed, this.style = PxButtonStyle.filled, this.expand = true, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final (bg, fg) = switch (style) {
      PxButtonStyle.filled => (c.accent, c.onAccent),
      PxButtonStyle.tinted => (c.accent.withOpacity(c.isDark ? 0.22 : 0.12), c.accent),
      PxButtonStyle.plain => (Colors.transparent, c.accent),
      PxButtonStyle.destructive => (c.destructive.withOpacity(c.isDark ? 0.22 : 0.12), c.destructive),
    };
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(width: 18, height: 18, child: CupertinoActivityIndicator(color: fg))
        else if (icon != null)
          Icon(icon, size: 20, color: fg),
        if ((icon != null || busy) && label.isNotEmpty) const SizedBox(width: Space.s),
        if (label.isNotEmpty)
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: fg))),
      ],
    );
    return Pressable(
      onTap: busy ? null : onPressed,
      child: Container(
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(100)),
        child: content,
      ),
    );
  }
}

/// A round icon button with a 44-point touch area.
class PxIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;
  final Color? background;
  final String? tooltip;
  const PxIconButton(this.icon, {super.key, this.onPressed, this.color, this.size = 24, this.background, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget w = Pressable(
      onTap: onPressed,
      scale: 0.88,
      child: Container(
        width: Space.tap,
        height: Space.tap,
        alignment: Alignment.center,
        decoration: background == null ? null : BoxDecoration(color: background, shape: BoxShape.circle),
        child: Icon(icon, size: size, color: color ?? c.accent),
      ),
    );
    if (tooltip != null) w = Semantics(label: tooltip, button: true, child: w);
    return w;
  }
}

/// An on/off switch that ticks when flipped.
class PxSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const PxSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return CupertinoSwitch(
      value: value,
      activeTrackColor: context.px.success,
      onChanged: onChanged == null
          ? null
          : (v) {
              Haptics.tick();
              onChanged!(v);
            },
    );
  }
}

/// A count badge, like on an app icon.
class PxBadge extends StatelessWidget {
  final int count;
  final bool muted;
  const PxBadge(this.count, {super.key, this.muted = false});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Container(
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: muted ? c.tertiaryLabel : c.accent, borderRadius: BorderRadius.circular(11)),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: PxType.footnote.copyWith(color: muted ? c.background : c.onAccent, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// A big, calm message for an empty list.
class PxEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  const PxEmptyState({super.key, required this.icon, required this.title, this.message, this.action});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(color: c.accent.withOpacity(0.12), shape: BoxShape.circle),
              child: Icon(icon, size: 38, color: c.accent),
            ),
            const SizedBox(height: Space.xl),
            Text(title, textAlign: TextAlign.center, style: PxType.title3.copyWith(color: c.label)),
            if (message != null) ...[
              const SizedBox(height: Space.s),
              Text(message!, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
            ],
            if (action != null) ...[const SizedBox(height: Space.xxl), action!],
          ],
        ),
      ),
    );
  }
}
