import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/settings/app_prefs.dart';
import '../tokens.dart';
import 'art_scenes.dart';
import 'live_clock.dart';
import 'live_scenes.dart';

/// Chat wallpapers. Stored as a short string:
///   'g:<id>' a gradient, 'l:<id>' a live scene, 'p:<file>' a photo you
///   picked, 'c:<argb>' a plain colour. Null means the plain background.
class Wallpapers {
  static const gradients = <String, List<Color>>{
    'dusk': [Color(0xFF2B1B5A), Color(0xFF8C3A7A), Color(0xFFF08A5D)],
    'ocean': [Color(0xFF041E3A), Color(0xFF0B4F7C), Color(0xFF2AA7C9)],
    'mint': [Color(0xFFD7F5EC), Color(0xFFA7E8D4), Color(0xFF6CC6B0)],
    'peach': [Color(0xFFFFE3D3), Color(0xFFFFC2A8), Color(0xFFFF9D86)],
    'lilac': [Color(0xFFEDE4FF), Color(0xFFD3C2FF), Color(0xFFB59CFF)],
    'night': [Color(0xFF05060A), Color(0xFF111827), Color(0xFF1F2937)],
    'forest': [Color(0xFF06150F), Color(0xFF0F3B2A), Color(0xFF1F6B4B)],
    'sky': [Color(0xFFDDEEFF), Color(0xFFB4D6FF), Color(0xFF86B8FF)],
    'sunrise': [Color(0xFF3A2A7A), Color(0xFFFF6B8A), Color(0xFFFFC27A)],
    'lagoon': [Color(0xFF0B3C49), Color(0xFF1B8A8F), Color(0xFF8EE3D0)],
    'plum': [Color(0xFF1B0B2E), Color(0xFF4B1D6E), Color(0xFF9B4FB0)],
    'rose': [Color(0xFF4A0F25), Color(0xFFC13B6A), Color(0xFFFFB3C7)],
    'steel': [Color(0xFF0F1419), Color(0xFF2B3A4A), Color(0xFF6B8299)],
    'honey': [Color(0xFF3D2A05), Color(0xFFC98A12), Color(0xFFFFE08A)],
    'moss': [Color(0xFF0C1A0C), Color(0xFF2E5A2E), Color(0xFF8DBF6F)],
    'ice': [Color(0xFFEAF6FF), Color(0xFFBFE3FF), Color(0xFF8FC8FF)],
    'blush': [Color(0xFFFFF0F3), Color(0xFFFFD0DC), Color(0xFFFFA8BF)],
    'cocoa': [Color(0xFF1E100A), Color(0xFF5A3322), Color(0xFFA5714F)],
    'neon': [Color(0xFF12002B), Color(0xFF7A00E0), Color(0xFFFF2E93)],
    'aqua': [Color(0xFF00243A), Color(0xFF007FA8), Color(0xFF5CE1E6)],
    'grape': [Color(0xFF14082E), Color(0xFF5B2A9E), Color(0xFFB794F6)],
    'lime': [Color(0xFF0E1F05), Color(0xFF4C8C0F), Color(0xFFD4F26B)],
    'clay': [Color(0xFF2A1410), Color(0xFFB8563A), Color(0xFFF2B38A)],
    'cloud': [Color(0xFFF1F5FA), Color(0xFFD8E2EE), Color(0xFFB4C4D8)],
    'ember2': [Color(0xFF1A0505), Color(0xFFB5260E), Color(0xFFFFA23A)],
    'galaxy2': [Color(0xFF05010F), Color(0xFF2D0B5C), Color(0xFF1B6BD6)],
    'peach2': [Color(0xFFFFE5D9), Color(0xFFFFB59E), Color(0xFFFF8A80)],
    'slate2': [Color(0xFF14171F), Color(0xFF2E3547), Color(0xFF55627F)],
  };

  static const gradientNames = {
    'dusk': 'Dusk', 'ocean': 'Ocean', 'mint': 'Mint', 'peach': 'Peach',
    'lilac': 'Lilac', 'night': 'Night', 'forest': 'Forest', 'sky': 'Sky',
    'sunrise': 'Sunrise', 'lagoon': 'Lagoon', 'plum': 'Plum', 'rose': 'Rose', 'steel': 'Steel', 'honey': 'Honey',
    'moss': 'Moss', 'ice': 'Ice', 'blush': 'Blush', 'cocoa': 'Cocoa', 'neon': 'Neon', 'aqua': 'Aqua', 'grape': 'Grape',
    'lime': 'Lime', 'clay': 'Clay', 'cloud': 'Cloud', 'ember2': 'Ember', 'galaxy2': 'Nebula', 'peach2': 'Coral', 'slate2': 'Slate',
  };

  static const live = <String, String>{
    'aquarium': 'Aquarium', 'jellyfish': 'Jellyfish', 'galaxy': 'Galaxy', 'aurora': 'Aurora', 'bokeh': 'Bokeh',
    'rain': 'Rainy night', 'fireflies': 'Fireflies', 'snow': 'Snowfall', 'matrix': 'Code rain', 'sunset': 'Sunset waves', 'lava': 'Lava lamp',
    'embers': 'Embers', 'leaves': 'Autumn leaves', 'sakura': 'Cherry blossom', 'confetti': 'Confetti', 'sparks': 'Sparks',
    'dandelion': 'Dandelion', 'lanterns': 'Lanterns', 'hearts': 'Hearts', 'neonrain': 'Neon rain', 'meteors': 'Meteor shower',
    'dust': 'Golden dust', 'plankton': 'Plankton', 'ash': 'Ashfall', 'stars': 'Starry night',
    'oceanday': 'Ocean', 'dunes': 'Dunes', 'sunrise': 'Sunrise', 'deepblue': 'Deep blue', 'candy': 'Candy waves',
    'pollen': 'Pollen', 'blizzard': 'Blizzard', 'petalsrose': 'Rose petals', 'goldrain': 'Gold rain', 'emeraldrain': 'Emerald rain',
    'bluesparks': 'Blue sparks', 'pinkstars': 'Pink stars', 'cosmicdust': 'Cosmic dust', 'fireflies2': 'Meadow lights', 'balloons': 'Balloons',
    'bigflakes': 'Snowflakes', 'autumnrain': 'Leaf storm', 'neonhearts': 'Neon hearts', 'comets': 'Comets', 'glitter': 'Glitter',
    'tropical': 'Tropical', 'twilightsea': 'Twilight sea', 'arctic': 'Arctic', 'roseTide': 'Rose tide', 'forestmist': 'Forest mist', 'lavaflow': 'Lava flow',
    'blobsocean': 'Ocean glow', 'blobsgold': 'Gold glow', 'blobsneon': 'Neon glow', 'blobsmono': 'Mono glow', 'blobssakura': 'Sakura glow',
    'orbit': 'Orbits', 'tunnel': 'Tunnel',
    'blobsdawn': 'Soft dawn', 'blobsmint': 'Mint glow', 'blobsberry': 'Berry glow', 'blobsfire': 'Fire glow',
    'synthwave': 'Synthwave', 'spiral': 'Spiral galaxy', 'equalizer': 'Equaliser', 'rings': 'Ripples', 'scope': 'Waveform', 'grid': 'Neon grid',
  };

  static String? _folder;

  static Future<void> init() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/wallpapers');
    if (!await dir.exists()) await dir.create(recursive: true);
    _folder = dir.path;
  }

  static String? photoPath(String? spec) {
    if (spec == null || !spec.startsWith('p:') || _folder == null) return null;
    final f = '$_folder/${spec.substring(2)}';
    return File(f).existsSync() ? f : null;
  }

  /// Lets the person pick a photo; returns its wallpaper string.
  static Future<String?> pickPhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || _folder == null) return null;
    final bytes = await FlutterImageCompress.compressWithFile(
      picked.path,
      minWidth: 1080,
      minHeight: 1920,
      quality: 82,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (bytes == null) return null;
    final name = 'wp_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File('$_folder/$name').writeAsBytes(bytes, flush: true);
    return 'p:$name';
  }

  /// Whether text on this wallpaper should be light.
  static bool isDark(String? spec, PxColors c) {
    if (spec == null) return c.isDark;
    if (spec.startsWith('g:')) {
      final g = gradients[spec.substring(2)];
      if (g == null) return c.isDark;
      return g[1].computeLuminance() < 0.4;
    }
    if (spec.startsWith('c:')) {
      final v = int.tryParse(spec.substring(2));
      return v == null ? c.isDark : Color(v).computeLuminance() < 0.4;
    }
    if (spec.startsWith('e:')) return (cuteSpecFor(spec.substring(2))?.bg.computeLuminance() ?? 1) < 0.4;
    if (spec.startsWith('a:')) return true;
    return true; // photos and live scenes get a dark veil
  }
}

/// Draws a wallpaper behind a chat.
class WallpaperView extends StatelessWidget {
  final String? spec;
  final bool animate;
  const WallpaperView({super.key, required this.spec, this.animate = true});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final s = spec;
    if (s == null) return ColoredBox(color: c.background);
    if (s.startsWith('g:')) {
      final g = Wallpapers.gradients[s.substring(2)];
      if (g == null) return ColoredBox(color: c.background);
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g),
        ),
      );
    }
    if (s.startsWith('c:')) {
      final v = int.tryParse(s.substring(2));
      return ColoredBox(color: v == null ? c.background : Color(v));
    }
    if (s.startsWith('p:')) {
      final path = Wallpapers.photoPath(s);
      if (path == null) return ColoredBox(color: c.background);
      return Stack(fit: StackFit.expand, children: [
        AppPrefs.instance.d('wallpaperBlur') > 0
            ? ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: AppPrefs.instance.d('wallpaperBlur'), sigmaY: AppPrefs.instance.d('wallpaperBlur'), tileMode: TileMode.clamp),
                child: Image.file(File(path), fit: BoxFit.cover, gaplessPlayback: true),
              )
            : Image.file(File(path), fit: BoxFit.cover, gaplessPlayback: true),
        ColoredBox(color: Colors.black.withOpacity(AppPrefs.instance.wallpaperDim)),
      ]);
    }
    if (s.startsWith('a:')) {
      final a = artSpecFor(s.substring(2));
      if (a == null) return ColoredBox(color: c.background);
      return RepaintBoundary(child: CustomPaint(painter: ArtPainter(a), size: Size.infinite));
    }
    if (s.startsWith('e:')) {
      final e = cuteSpecFor(s.substring(2));
      if (e == null) return ColoredBox(color: c.background);
      return RepaintBoundary(child: CustomPaint(painter: CutePainter(e), size: Size.infinite));
    }
    if (s.startsWith('l:')) {
      return Stack(fit: StackFit.expand, children: [
        LiveScene(id: s.substring(2), animate: animate),
        ColoredBox(color: Colors.black.withOpacity(AppPrefs.instance.wallpaperDim)),
      ]);
    }
    return ColoredBox(color: c.background);
  }
}

/// A live scene that animates while on screen.
class LiveScene extends StatefulWidget {
  final String id;
  final bool animate;
  const LiveScene({super.key, required this.id, this.animate = true});

  @override
  State<LiveScene> createState() => _LiveSceneState();
}

class _LiveSceneState extends State<LiveScene> {
  final _still = ValueNotifier<double>(11);
  bool _attached = false;

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      LiveClock.instance.attach();
      _attached = true;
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
    return RepaintBoundary(
      child: CustomPaint(
        painter: livePainter(widget.id, widget.animate ? LiveClock.instance.seconds : _still, context.px.accent),
        size: Size.infinite,
      ),
    );
  }
}
