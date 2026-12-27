import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../settings/settings_service.dart';

enum WallpaperKind { none, color, gradient, image, live }

/// A ready-made look: colours plus a background.
class ThemePreset {
  final String id;
  final String name;
  final Color accent;
  final Color base;
  final Color? sent;
  final Color? received;
  final WallpaperKind wallpaper;
  final String wallpaperValue;
  final double dim;
  const ThemePreset({
    required this.id,
    required this.name,
    required this.accent,
    this.base = Colors.black,
    this.sent,
    this.received,
    this.wallpaper = WallpaperKind.none,
    this.wallpaperValue = '',
    this.dim = 0,
  });
}

class GradientPreset {
  final String id;
  final String name;
  final List<Color> colors;
  const GradientPreset(this.id, this.name, this.colors);
}

class LiveInfo {
  final String id;
  final String name;
  const LiveInfo(this.id, this.name);
}

/// Everything the Customization screen can change. One shared instance; the
/// app redraws whenever it changes.
class ThemeSettings extends ChangeNotifier {
  ThemeSettings._();
  static final ThemeSettings _instance = ThemeSettings._();
  factory ThemeSettings() => _instance;

  static const defaultAccent = Color(0xFF0D9488);

  static const presets = <ThemePreset>[
    ThemePreset(id: 'teal', name: 'PeerX Teal', accent: defaultAccent),
    ThemePreset(id: 'midnight', name: 'Midnight', accent: Color(0xFF3B82F6), base: Color(0xFF05070F)),
    ThemePreset(id: 'violet', name: 'Violet', accent: Color(0xFF8B5CF6), base: Color(0xFF07050F)),
    ThemePreset(id: 'rose', name: 'Rose', accent: Color(0xFFF43F5E), base: Color(0xFF0F0508)),
    ThemePreset(id: 'forest', name: 'Forest', accent: Color(0xFF22C55E), base: Color(0xFF040A06),
        wallpaper: WallpaperKind.live, wallpaperValue: 'fireflies', dim: 0.15),
    ThemePreset(id: 'sunset', name: 'Sunset', accent: Color(0xFFF97316), base: Color(0xFF0F0804),
        wallpaper: WallpaperKind.live, wallpaperValue: 'sunset', dim: 0.2),
    ThemePreset(id: 'ocean', name: 'Ocean', accent: Color(0xFF06B6D4), base: Color(0xFF020A10),
        wallpaper: WallpaperKind.live, wallpaperValue: 'aquarium', dim: 0.2),
    ThemePreset(id: 'galaxy', name: 'Galaxy', accent: Color(0xFFA78BFA), base: Color(0xFF03030A),
        wallpaper: WallpaperKind.live, wallpaperValue: 'galaxy', dim: 0.1),
    ThemePreset(id: 'aurora', name: 'Aurora', accent: Color(0xFF34D399), base: Color(0xFF02080A),
        wallpaper: WallpaperKind.live, wallpaperValue: 'aurora', dim: 0.1),
    ThemePreset(id: 'cyber', name: 'Cyber', accent: Color(0xFFEC4899), base: Colors.black,
        sent: Color(0xFF9D174D), wallpaper: WallpaperKind.live, wallpaperValue: 'matrix', dim: 0.35),
    ThemePreset(id: 'mono', name: 'Mono', accent: Color(0xFFE5E5E5), base: Colors.black,
        sent: Color(0xFF3A3A3A)),
    ThemePreset(id: 'ember', name: 'Ember', accent: Color(0xFFEF4444), base: Color(0xFF0C0404),
        wallpaper: WallpaperKind.live, wallpaperValue: 'lava', dim: 0.25),
  ];

  static const gradients = <GradientPreset>[
    GradientPreset('dusk', 'Dusk', [Color(0xFF1F1147), Color(0xFF7A2E6E), Color(0xFFE56B5D)]),
    GradientPreset('deep', 'Deep sea', [Color(0xFF020B1A), Color(0xFF053B50), Color(0xFF0B7285)]),
    GradientPreset('pine', 'Pine', [Color(0xFF03130C), Color(0xFF0B3D2A), Color(0xFF1B6B47)]),
    GradientPreset('ember', 'Ember', [Color(0xFF1A0505), Color(0xFF6B1414), Color(0xFFD9541E)]),
    GradientPreset('berry', 'Berry', [Color(0xFF14041F), Color(0xFF5B1A6B), Color(0xFFC2417A)]),
    GradientPreset('slate', 'Slate', [Color(0xFF0B0D12), Color(0xFF1F2733), Color(0xFF3B4A5E)]),
    GradientPreset('mint', 'Mint', [Color(0xFF031A17), Color(0xFF0E5C54), Color(0xFF5FD3B5)]),
    GradientPreset('sky', 'Sky', [Color(0xFF04122B), Color(0xFF1D4E89), Color(0xFF7FB7E6)]),
    GradientPreset('gold', 'Gold', [Color(0xFF140E02), Color(0xFF6B4A0B), Color(0xFFE0A526)]),
  ];

  static const lives = <LiveInfo>[
    LiveInfo('aquarium', 'Aquarium'),
    LiveInfo('jellyfish', 'Jellyfish'),
    LiveInfo('galaxy', 'Galaxy'),
    LiveInfo('aurora', 'Aurora'),
    LiveInfo('rain', 'Rainy night'),
    LiveInfo('fireflies', 'Fireflies'),
    LiveInfo('snow', 'Snowfall'),
    LiveInfo('matrix', 'Code rain'),
    LiveInfo('sunset', 'Sunset waves'),
    LiveInfo('lava', 'Lava lamp'),
    LiveInfo('bokeh', 'Bokeh'),
  ];

  static const _key = 'theme_v1';

  // ── State ───────────────────────────────────────────────────────────────

  String        presetId       = 'teal';
  Color         accent         = defaultAccent;
  Color         base           = Colors.black;
  Color?        sent;
  Color?        received;
  Color?        header;
  Color?        menu;
  Color?        button;
  double        radius         = 18;
  double        fontScale      = 1.0;
  WallpaperKind wallpaper      = WallpaperKind.none;
  String        wallpaperValue = '';
  double        dim            = 0;
  double        blur           = 0;
  bool          animate        = true;

  String? _imageFolder;

  Future<void> load() async {
    try {
      final base0 = await getApplicationDocumentsDirectory();
      final dir = Directory('${base0.path}/wallpapers');
      if (!await dir.exists()) await dir.create(recursive: true);
      _imageFolder = dir.path;
    } catch (_) {}
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      presetId       = (j['p'] as String?) ?? presetId;
      accent         = Color((j['a'] as int?) ?? accent.value);
      base           = Color((j['b'] as int?) ?? base.value);
      sent           = j['s'] == null ? null : Color(j['s'] as int);
      received       = j['r'] == null ? null : Color(j['r'] as int);
      header         = j['h'] == null ? null : Color(j['h'] as int);
      menu           = j['m'] == null ? null : Color(j['m'] as int);
      button         = j['bt'] == null ? null : Color(j['bt'] as int);
      radius         = ((j['rad'] as num?) ?? radius).toDouble().clamp(6, 28);
      fontScale      = ((j['fs'] as num?) ?? fontScale).toDouble().clamp(0.8, 1.4);
      wallpaper      = WallpaperKind.values.firstWhere(
          (k) => k.name == j['wk'], orElse: () => WallpaperKind.none);
      wallpaperValue = (j['wv'] as String?) ?? '';
      dim            = ((j['dim'] as num?) ?? 0).toDouble().clamp(0, 0.85);
      blur           = ((j['blur'] as num?) ?? 0).toDouble().clamp(0, 24);
      animate        = (j['an'] as bool?) ?? true;
    } catch (_) {}
  }

  Map<String, dynamic> toJson() => {
        'p': presetId,
        'a': accent.value,
        'b': base.value,
        if (sent != null) 's': sent!.value,
        if (received != null) 'r': received!.value,
        if (header != null) 'h': header!.value,
        if (menu != null) 'm': menu!.value,
        if (button != null) 'bt': button!.value,
        'rad': radius,
        'fs': fontScale,
        'wk': wallpaper.name,
        'wv': wallpaperValue,
        'dim': dim,
        'blur': blur,
        'an': animate,
      };

  void _changed() {
    SettingsService().putString(_key, jsonEncode(toJson()));
    notifyListeners();
  }

  // ── Changes ─────────────────────────────────────────────────────────────

  void applyPreset(ThemePreset p) {
    presetId       = p.id;
    accent         = p.accent;
    base           = p.base;
    sent           = p.sent;
    received       = p.received;
    header         = null;
    menu           = null;
    button         = null;
    wallpaper      = p.wallpaper;
    wallpaperValue = p.wallpaperValue;
    dim            = p.dim;
    blur           = 0;
    _changed();
  }

  void setAccent(Color c)   { presetId = 'custom'; accent = c; _changed(); }
  void setBase(Color c)     { presetId = 'custom'; base = c; _changed(); }
  void setSent(Color? c)    { sent = c; _changed(); }
  void setReceived(Color? c){ received = c; _changed(); }
  void setHeader(Color? c)  { header = c; _changed(); }
  void setMenu(Color? c)    { menu = c; _changed(); }
  void setButton(Color? c)  { button = c; _changed(); }
  void setRadius(double v)  { radius = v; _changed(); }
  void setFontScale(double v) { fontScale = v; _changed(); }
  void setDim(double v)     { dim = v; _changed(); }
  void setBlur(double v)    { blur = v; _changed(); }
  void setAnimate(bool v)   { animate = v; _changed(); }

  void setWallpaper(WallpaperKind k, [String value = '']) {
    wallpaper = k;
    wallpaperValue = value;
    if (k == WallpaperKind.none) dim = 0;
    if ((k == WallpaperKind.live || k == WallpaperKind.image) && dim == 0) dim = 0.2;
    _changed();
  }

  void reset() {
    radius = 18;
    fontScale = 1.0;
    animate = true;
    applyPreset(presets.first); // also clears header, menu and button colours
  }

  // ── Photo wallpaper ─────────────────────────────────────────────────────

  String? get imagePath {
    if (wallpaper != WallpaperKind.image || _imageFolder == null || wallpaperValue.isEmpty) return null;
    final f = '$_imageFolder/$wallpaperValue';
    return File(f).existsSync() ? f : null;
  }

  Future<bool> pickPhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || _imageFolder == null) return false;
    final bytes = await FlutterImageCompress.compressWithFile(
      picked.path,
      minWidth: 1080,
      minHeight: 1920,
      quality: 82,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (bytes == null) return false;
    final name = 'wall_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File('$_imageFolder/$name').writeAsBytes(bytes, flush: true);
    final old = imagePath;
    wallpaper = WallpaperKind.image;
    wallpaperValue = name;
    if (dim == 0) dim = 0.25;
    _changed();
    if (old != null) {
      try { await File(old).delete(); } catch (_) {}
    }
    return true;
  }

  // ── Derived colours ─────────────────────────────────────────────────────

  bool get hasWallpaper => wallpaper != WallpaperKind.none;

  static Color lift(Color base, double amount) => Color.lerp(base, Colors.white, amount)!;

  Color get sentColor     => sent ?? accent;
  Color get receivedColor => received ?? lift(base, 0.10);

  /// The untouched PeerX look keeps its exact original colours; every other
  /// theme lets its accent colour wash lightly over headers and menus.
  bool get isDefaultLook => presetId == 'teal';

  Color _tint(Color c, [double amount = 0.07]) =>
      isDefaultLook ? c : Color.lerp(c, accent, amount)!;

  /// Headers and bars are see-through by default, so the theme or wallpaper
  /// shows behind them. This is the colour only if you pick one yourself.
  bool  get customHeader => header != null;
  Color get headerColor => header ?? base;
  Color get buttonColor => button ?? accent;

  Color get cardColor   => menu ?? _tint(lift(base, 0.05));
  Color get raisedColor => menu != null ? lift(menu!, 0.06) : _tint(lift(base, 0.10));
  Color get borderColor => lift(menu ?? _tint(lift(base, 0.05)), 0.12);

  /// Text that stays readable on [c].
  static Color onColor(Color c) => c.computeLuminance() > 0.55 ? Colors.black : Colors.white;

  GradientPreset? get gradient {
    for (final g in gradients) {
      if (g.id == wallpaperValue) return g;
    }
    return null;
  }
}
