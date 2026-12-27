import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../core/theme/theme_settings.dart';
import 'live_backgrounds.dart';
import 'live_clock.dart';

/// The background behind a page: the base colour, then a colour, gradient,
/// photo or live scene, then a dark veil so text stays readable.
class WallpaperLayer extends StatelessWidget {
  const WallpaperLayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeSettings(),
      builder: (context, _) {
        final t = ThemeSettings();
        return IgnorePointer(
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: t.base),
                _scene(t),
                if (t.dim > 0 && t.hasWallpaper)
                  ColoredBox(color: Colors.black.withOpacity(t.dim)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _scene(ThemeSettings t) {
    switch (t.wallpaper) {
      case WallpaperKind.none:
        return const SizedBox.shrink();
      case WallpaperKind.color:
        final v = int.tryParse(t.wallpaperValue);
        return v == null ? const SizedBox.shrink() : ColoredBox(color: Color(v));
      case WallpaperKind.gradient:
        final g = t.gradient;
        if (g == null) return const SizedBox.shrink();
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: g.colors,
            ),
          ),
        );
      case WallpaperKind.image:
        final path = t.imagePath;
        if (path == null) return const SizedBox.shrink();
        Widget img = Image.file(File(path), fit: BoxFit.cover, gaplessPlayback: true);
        if (t.blur > 0) {
          img = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: t.blur, sigmaY: t.blur, tileMode: TileMode.clamp),
            child: img,
          );
        }
        return img;
      case WallpaperKind.live:
        return LiveScene(id: t.wallpaperValue, animate: t.animate);
    }
  }
}

/// A live scene that animates while visible. With animation off it shows one
/// still frame.
class LiveScene extends StatefulWidget {
  final String id;
  final bool animate;
  const LiveScene({super.key, required this.id, this.animate = true});

  @override
  State<LiveScene> createState() => _LiveSceneState();
}

class _LiveSceneState extends State<LiveScene> {
  static const _stillFrame = 11.0;
  final _still = ValueNotifier<double>(_stillFrame);
  bool _attached = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(LiveScene old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.animate && !_attached) {
      LiveClock.instance.attach();
      _attached = true;
    } else if (!widget.animate && _attached) {
      LiveClock.instance.detach();
      _attached = false;
    }
  }

  @override
  void dispose() {
    if (_attached) LiveClock.instance.detach();
    _still.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = widget.animate ? LiveClock.instance.seconds : _still;
    return CustomPaint(
      painter: livePainter(widget.id, clock, ThemeSettings().accent),
      size: Size.infinite,
    );
  }
}


/// What sits behind a big pinned title. Same as the page behind it, so it
/// looks see-through; content that scrolls underneath is blurred (over a
/// wallpaper) or hidden (plain background) so the title stays readable.
class AppHeaderBackground extends StatelessWidget {
  const AppHeaderBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeSettings(),
      builder: (context, _) {
        final t = ThemeSettings();
        if (t.customHeader) return ColoredBox(color: t.headerColor);
        if (!t.hasWallpaper) return ColoredBox(color: t.base);
        return ClipRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: ColoredBox(color: Colors.black.withOpacity(0.18)),
          ),
        );
      },
    );
  }
}
