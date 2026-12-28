import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../core/settings/app_prefs.dart';
import '../../../design/glass.dart';
import '../../../design/haptics.dart';
import '../../../design/tokens.dart';

class MenuAction {
  final String label;
  final IconData icon;
  final bool destructive;
  final VoidCallback onTap;
  const MenuAction(this.label, this.icon, this.onTap, {this.destructive = false});
}

const quickReactions = ['❤️', '\u{1F44D}', '\u{1F602}', '\u{1F62E}', '\u{1F622}', '\u{1F64F}'];

/// The message that is lifted right now, so the list can hide the original
/// while its copy floats above the blur.
final liftedMessage = ValueNotifier<String?>(null);

// Sizes used for the layout.
const _menuW = 250.0;
const _rowH = 46.0;
const _barH = 52.0;
const _gap = 8.0;
const _edge = 12.0;

/// Long-press on a message, like Messages: the chat blurs, the message lifts
/// out of the list (a snapshot of the real bubble, so it looks exactly the
/// same), reactions sit right above it and the actions right below it. The
/// whole group always fits on screen: it slides up or down as one, and a very
/// tall message is shrunk to fit.
Future<void> showMessageMenu(
  BuildContext context, {
  required GlobalKey anchor,
  required String messageId,
  required bool mine,
  String? myReaction,
  required void Function(String emoji)? onReact,
  VoidCallback? onMoreReactions,
  required List<MenuAction> actions,
}) async {
  final obj = anchor.currentContext?.findRenderObject();
  if (obj is! RenderBox || !obj.attached || !obj.hasSize) return;
  final rect = obj.localToGlobal(Offset.zero) & obj.size;

  ui.Image? shot;
  if (obj is RenderRepaintBoundary) {
    try {
      shot = await obj.toImage(pixelRatio: MediaQuery.of(context).devicePixelRatio);
    } catch (_) {}
  }
  if (!context.mounted) {
    shot?.dispose();
    return;
  }

  liftedMessage.value = shot == null ? null : messageId;
  try {
    await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: AppPrefs.instance.reduceMotion ? Duration.zero : const Duration(milliseconds: 340),
      reverseTransitionDuration: AppPrefs.instance.reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
      pageBuilder: (ctx, anim, _) => _MenuOverlay(
        anim: anim,
        source: rect,
        shot: shot,
        mine: mine,
        myReaction: myReaction,
        onReact: onReact,
        onMoreReactions: onMoreReactions,
        actions: actions,
      ),
    ));
  } finally {
    // Let the copy fly back into place before showing the original.
    if (!AppPrefs.instance.reduceMotion) await Future<void>.delayed(const Duration(milliseconds: 230));
    if (liftedMessage.value == messageId) liftedMessage.value = null;
    shot?.dispose();
  }
}

/// Where everything goes, worked out once from the screen and the message.
class _Layout {
  final Rect bubble;
  final Offset bar; // top-left
  final Offset menu; // top-left
  final double menuH;
  final bool menuScrolls;
  _Layout(this.bubble, this.bar, this.menu, this.menuH, this.menuScrolls);

  static _Layout of({
    required Size screen,
    required EdgeInsets safe,
    required Rect source,
    required bool mine,
    required bool hasBar,
    required double barW,
    required int actionCount,
  }) {
    final top = safe.top + _edge;
    final bottom = screen.height - safe.bottom - _edge;
    final avail = bottom - top;
    final barBlock = hasBar ? _barH + _gap : 0.0;
    final menuFull = actionCount * _rowH + math.max(0, actionCount - 1) * 0.5;

    // The menu gets what it needs, but always leaves room for some message.
    const minBubble = 72.0;
    final menuMax = math.max(_rowH * 3, avail - barBlock - _gap - minBubble);
    final menuH = math.min(menuFull, menuMax);

    // A message taller than what is left is shrunk to fit.
    final bubbleRoom = math.max(40.0, avail - barBlock - _gap - menuH);
    final scale = math.min(1.0, bubbleRoom / source.height);
    final bw = source.width * scale, bh = source.height * scale;

    // Keep the message where it was if possible; otherwise slide the whole
    // group just enough to fit.
    final groupH = barBlock + bh + _gap + menuH;
    var groupTop = source.top - barBlock;
    groupTop = groupTop.clamp(top, math.max(top, bottom - groupH));

    final bLeft = mine ? source.right - bw : source.left;
    final bubble = Rect.fromLTWH(bLeft, groupTop + barBlock, bw, bh);

    double alignX(double w) {
      final x = mine ? bubble.right - w : bubble.left;
      return x.clamp(_edge, math.max(_edge, screen.width - w - _edge));
    }

    return _Layout(
      bubble,
      Offset(alignX(barW), groupTop),
      Offset(alignX(_menuW), bubble.bottom + _gap),
      menuH,
      menuFull > menuH,
    );
  }
}

class _MenuOverlay extends StatelessWidget {
  final Animation<double> anim;
  final Rect source;
  final ui.Image? shot;
  final bool mine;
  final String? myReaction;
  final void Function(String emoji)? onReact;
  final VoidCallback? onMoreReactions;
  final List<MenuAction> actions;

  const _MenuOverlay({
    required this.anim,
    required this.source,
    required this.shot,
    required this.mine,
    required this.myReaction,
    required this.onReact,
    required this.onMoreReactions,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final mq = MediaQuery.of(context);
    void close() => Navigator.of(context).pop();

    final hasBar = onReact != null && AppPrefs.instance.b('menuReactions') && !mine;
    final emojiCount = quickReactions.length + (onMoreReactions != null ? 1 : 0);
    final barW = emojiCount * 44.0 + Space.xs * 2;
    final lay = _Layout.of(
      screen: mq.size,
      safe: mq.padding,
      source: source,
      mine: mine,
      hasBar: hasBar,
      barW: barW,
      actionCount: actions.length,
    );

    // The message moves with a spring; the bar and menu grow out of it.
    final move = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
    final pop = CurvedAnimation(parent: anim, curve: const Interval(0.25, 1, curve: Curves.easeOutBack), reverseCurve: const Interval(0, 0.6, curve: Curves.easeIn));
    final fade = CurvedAnimation(parent: anim, curve: const Interval(0.2, 0.8, curve: Curves.easeOut), reverseCurve: Curves.easeIn);

    return Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle(
        style: PxType.body.copyWith(decoration: TextDecoration.none),
        child: Stack(children: [
          // Blur and dim the chat. Tap anywhere to close.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: close,
              child: AnimatedBuilder(
                animation: anim,
                builder: (context, _) {
                  final t = anim.value.clamp(0.0, 1.0);
                  return BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: AppPrefs.instance.d('menuBlur') * t, sigmaY: AppPrefs.instance.d('menuBlur') * t),
                    child: ColoredBox(color: Colors.black.withValues(alpha: (AppPrefs.instance.d('menuDim') + (c.isDark ? 0.1 : -0.07)).clamp(0.0, 0.9) * t)),
                  );
                },
              ),
            ),
          ),

          // The lifted message.
          if (shot != null)
            AnimatedBuilder(
              animation: move,
              builder: (context, _) {
                final r = Rect.lerp(source, lay.bubble, move.value)!;
                final t = anim.value.clamp(0.0, 1.0);
                return Positioned.fromRect(
                  rect: r,
                  child: GestureDetector(
                    onTap: close,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.22 * t), blurRadius: 24 * t, offset: Offset(0, 8 * t))],
                      ),
                      child: RawImage(image: shot, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                    ),
                  ),
                );
              },
            ),

          // Reactions, just above the message.
          if (hasBar)
            Positioned(
              left: lay.bar.dx,
              top: lay.bar.dy,
              child: FadeTransition(
                opacity: fade,
                child: ScaleTransition(
                  scale: pop,
                  alignment: mine ? Alignment.bottomRight : Alignment.bottomLeft,
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(100),
                    padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < quickReactions.length; i++)
                        _Emoji(
                          quickReactions[i],
                          index: i,
                          anim: anim,
                          selected: quickReactions[i] == myReaction,
                          onTap: () {
                            Haptics.send();
                            close();
                            onReact!(quickReactions[i]);
                          },
                        ),
                      if (onMoreReactions != null)
                        GestureDetector(
                          onTap: () {
                            close();
                            onMoreReactions!();
                          },
                          child: Container(
                            width: 40,
                            height: 40,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(color: c.fill, shape: BoxShape.circle),
                            child: Icon(CupertinoIcons.add, size: 20, color: c.secondaryLabel),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),

          // Actions, just below the message.
          Positioned(
            left: lay.menu.dx,
            top: lay.menu.dy,
            width: _menuW,
            child: FadeTransition(
              opacity: fade,
              child: ScaleTransition(
                scale: pop,
                alignment: mine ? Alignment.topRight : Alignment.topLeft,
                child: GlassSurface(
                  borderRadius: BorderRadius.circular(14),
                  tint: c.isDark ? const Color(0xEB2C2C2E) : const Color(0xF2F9F9F9),
                  child: SizedBox(
                    height: lay.menuH,
                    child: SingleChildScrollView(
                      padding: EdgeInsets.zero,
                      physics: lay.menuScrolls ? const BouncingScrollPhysics() : const NeverScrollableScrollPhysics(),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) Container(height: 0.5, color: c.separator),
                          _ActionRow(actions[i], onTap: () {
                            Haptics.tap();
                            close();
                            actions[i].onTap();
                          }),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Emoji extends StatefulWidget {
  final String emoji;
  final int index;
  final Animation<double> anim;
  final bool selected;
  final VoidCallback onTap;
  const _Emoji(this.emoji, {required this.index, required this.anim, required this.selected, required this.onTap});

  @override
  State<_Emoji> createState() => _EmojiState();
}

class _EmojiState extends State<_Emoji> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    // Each emoji pops in a moment after the one before it.
    final start = (0.3 + widget.index * 0.08).clamp(0.0, 0.9);
    final popIn = CurvedAnimation(parent: widget.anim, curve: Interval(start, 1, curve: Curves.easeOutBack), reverseCurve: Curves.easeIn);
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: ScaleTransition(
        scale: popIn,
        child: AnimatedScale(
          scale: _down ? 1.35 : 1,
          duration: Motion.fast,
          curve: Curves.easeOutBack,
          child: Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: widget.selected ? c.accent.withValues(alpha: 0.25) : Colors.transparent, shape: BoxShape.circle),
            child: Text(widget.emoji, style: const TextStyle(fontSize: 26)),
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatefulWidget {
  final MenuAction action;
  final VoidCallback onTap;
  const _ActionRow(this.action, {required this.onTap});

  @override
  State<_ActionRow> createState() => _ActionRowState();
}

class _ActionRowState extends State<_ActionRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final color = widget.action.destructive ? c.destructive : c.label;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: Container(
        height: _rowH,
        color: _down ? c.fill : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: Space.l),
        child: Row(
          children: [
            Expanded(child: Text(widget.action.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: color))),
            const SizedBox(width: Space.s),
            Icon(widget.action.icon, size: 20, color: color),
          ],
        ),
      ),
    );
  }
}
