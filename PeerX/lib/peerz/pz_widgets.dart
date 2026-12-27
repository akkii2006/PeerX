import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'pz_avatar.dart';
import 'pz_store.dart';
import 'pz_theme.dart';

/// A full-screen page that sits over PeerZ and fades in. It isn't opaque, so
/// PeerZ shows through behind it while it is being swiped away.
Route<T> pzFullRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (context, _, __) => builder(context),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
    );

/// Swipe down to close, with the page following the finger: it moves, shrinks,
/// rounds its corners and lets what is behind show through. Let go far enough
/// (or fast enough) and it slides away; otherwise it springs back.
class PzSwipeDown extends StatefulWidget {
  final Widget child;
  final VoidCallback onDismiss; // after it has slid away: close the page
  final VoidCallback? onStart; // a drag began (pause things)
  final VoidCallback? onCancel; // it sprang back (carry on)
  final bool enabled;
  const PzSwipeDown({super.key, required this.child, required this.onDismiss, this.onStart, this.onCancel, this.enabled = true});

  @override
  State<PzSwipeDown> createState() => _PzSwipeDownState();
}

class _PzSwipeDownState extends State<PzSwipeDown> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  double _drag = 0;
  double _from = 0, _to = 0;
  bool _gone = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      final t = _c.value;
      setState(() => _drag = _from + (_to - _from) * t);
    });
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && _gone) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _animateTo(double to, Duration d, Curve curve) {
    _from = _drag;
    _to = to;
    _c
      ..duration = d
      ..value = 0;
    _c.animateTo(1, curve: curve);
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final p = (_drag / (h * 0.6)).clamp(0.0, 1.0);
    return Stack(fit: StackFit.expand, children: [
      // What is behind darkens less as the page goes.
      ColoredBox(color: Colors.black.withValues(alpha: 1 - p * 0.85)),
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: widget.enabled && !_gone
            ? (_) {
                _c.stop();
                _dragging = true;
                widget.onStart?.call();
              }
            : null,
        onVerticalDragUpdate: widget.enabled && !_gone
            ? (d) {
                if (!_dragging) return;
                setState(() => _drag = (_drag + d.delta.dy).clamp(0.0, h));
              }
            : null,
        onVerticalDragEnd: widget.enabled && !_gone
            ? (d) {
                if (!_dragging) return;
                _dragging = false;
                final v = d.primaryVelocity ?? 0;
                if (_drag > 120 || v > 700) {
                  _gone = true;
                  HapticFeedback.lightImpact();
                  final left = (h - _drag) / h;
                  _animateTo(h, Duration(milliseconds: (80 + 200 * left).round()), Curves.easeIn);
                } else {
                  _animateTo(0, const Duration(milliseconds: 320), Curves.elasticOut);
                  widget.onCancel?.call();
                }
              }
            : null,
        onVerticalDragCancel: () {
          if (!_dragging) return;
          _dragging = false;
          _animateTo(0, const Duration(milliseconds: 260), Curves.easeOutCubic);
          widget.onCancel?.call();
        },
        child: Transform.translate(
          offset: Offset(0, _drag),
          child: Transform.scale(
            scale: 1 - p * 0.18,
            child: ClipRRect(borderRadius: BorderRadius.circular(p * 34), child: widget.child),
          ),
        ),
      ),
    ]);
  }
}

/// A round avatar with a ring when there is a story: bright (the accent) if
/// there is one I haven't seen, grey once seen, none without a story.
class PzRingAvatar extends StatelessWidget {
  final String id; // a friend, or me
  final double size;
  final VoidCallback? onTap;
  const PzRingAvatar({super.key, required this.id, this.size = 50, this.onTap});

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final me = id == pz.me;
    final list = pz.storiesOf(id);
    final fresh = !me && list.any((s) => !s.seen);
    final ring = list.isEmpty ? null : (fresh || me ? kGold : kFg30);
    final avatar = PzAvatar(cfg: me ? pz.myAvatar : (pz.friends[id]?.avatar ?? AvatarCfg.fromName(id)), size: size);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(ring == null ? 0 : 3),
        decoration: ring == null ? null : BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring, width: 3)),
        child: avatar,
      ),
    );
  }
}

/// A small heading used at the top of a PeerZ page, so they all line up.
class PzPageTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const PzPageTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
        child: Row(children: [
          Expanded(child: Text(text, style: TextStyle(color: kFg, fontSize: 30, fontWeight: FontWeight.w900, height: 1.1))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// A label above a field, the same everywhere.
class PzFieldLabel extends StatelessWidget {
  final String text;
  const PzFieldLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Text(text.toUpperCase(), style: TextStyle(color: kMuted, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1)),
      );
}

InputDecoration pzFieldDecoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: kFg38),
      filled: true,
      fillColor: kCard,
      counterStyle: TextStyle(color: kMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    );

/// Opens a friend's stories (does nothing if they have none).
void openPzStory(BuildContext context, String owner, Widget Function(String owner) viewer) {
  if (PeerZ.instance.storiesOf(owner).isEmpty) return;
  Navigator.of(context).push(pzFullRoute<void>((_) => viewer(owner)));
}

/// The tiny preview, blurred, with progress, while a file is on its way.
class PzComing extends StatelessWidget {
  final PzBlob? blob;
  const PzComing({super.key, this.blob});

  @override
  Widget build(BuildContext context) {
    final t = blob?.thumb ?? '';
    final v = blob == null ? null : PeerZ.instance.progress[blob!.id];
    Uint8List? small;
    try {
      if (t.isNotEmpty) small = base64Decode(t);
    } catch (_) {}
    return ColoredBox(
      color: kCard,
      child: Stack(fit: StackFit.expand, children: [
        if (small != null) ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: Image.memory(small, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox())),
        Center(
          child: Container(
            width: 46,
            height: 46,
            padding: const EdgeInsets.all(11),
            decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
            child: CircularProgressIndicator(value: v, strokeWidth: 3, color: Colors.white),
          ),
        ),
      ]),
    );
  }
}
