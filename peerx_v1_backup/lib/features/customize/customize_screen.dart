import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import '../../core/theme/theme_settings.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/widgets/live_backgrounds.dart';
import '../../shared/widgets/live_clock.dart';

/// Themes, colours, bubbles, backgrounds and text size.
class CustomizeScreen extends StatefulWidget {
  const CustomizeScreen({super.key});

  @override
  State<CustomizeScreen> createState() => _CustomizeScreenState();
}

class _CustomizeScreenState extends State<CustomizeScreen> {
  final _t = ThemeSettings();

  @override
  void initState() {
    super.initState();
    _t.addListener(_onChange);
  }

  @override
  void dispose() {
    _t.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  // ── Colour picker ────────────────────────────────────────────────────────

  Future<void> _pickColor({
    required String title,
    required Color current,
    required void Function(Color) onPicked,
    VoidCallback? onReset,
  }) async {
    var chosen = current;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: AppTheme.menuRaised,
        title: Text(title),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: current,
            onColorChanged: (c) => chosen = c,
            enableAlpha: false,
            hexInputBar: true,
            labelTypes: const [],
            pickerAreaHeightPercent: 0.7,
            displayThumbColor: true,
          ),
        ),
        actions: [
          if (onReset != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx, false);
                onReset();
              },
              child: const Text('Reset'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apply')),
        ],
      ),
    );
    if (ok == true) onPicked(chosen);
  }

  // ── Building blocks ──────────────────────────────────────────────────────

  Widget _section(String title, {String? hint, required Widget child}) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(title,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 10),
                child: Text(hint, style: const TextStyle(fontSize: 12.5, color: AppTheme.textMuted)),
              ),
            child,
          ],
        ),
      );

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surfaceCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.border),
        ),
        child: child,
      );

  Widget _swatch(Color c, {required bool selected, required VoidCallback onTap, Widget? child}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(color: selected ? Colors.white : Colors.white24, width: selected ? 3 : 1),
          ),
          child: child,
        ),
      );

  Widget _colorRow(String label, Color color, VoidCallback onTap, {VoidCallback? onReset, bool isDefault = false}) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        onTap: onTap,
        title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14.5)),
        subtitle: isDefault
            ? const Text('Follows the theme', style: TextStyle(color: AppTheme.textMuted, fontSize: 12))
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onReset != null && !isDefault)
              IconButton(
                tooltip: 'Back to default',
                icon: const Icon(Icons.restart_alt_rounded, color: AppTheme.textMuted, size: 20),
                onPressed: onReset,
              ),
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white38),
              ),
            ),
          ],
        ),
      );

  // ── Sections ─────────────────────────────────────────────────────────────

  Widget _preview() {
    return Container(
      height: 190,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The real background, in a box.
          const _PreviewBackground(),
          // A little top bar, so header colour changes show up here too.
          Positioned(
            top: 0, left: 0, right: 0,
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              color: _t.customHeader ? _t.headerColor : Colors.transparent,
              child: Row(
                children: [
                  Text('PeerX',
                      style: TextStyle(
                          fontSize: 17 * _t.fontScale,
                          fontWeight: FontWeight.w800,
                          color: ThemeSettings.onColor(_t.headerColor))),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: _t.buttonColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text('Button',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ThemeSettings.onColor(_t.buttonColor))),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: _bubble('Hey! How is the new look?', false),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: _bubble('Love it, it is so smooth', true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(String text, bool mine) {
    final r = _t.radius;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mine ? _t.sentColor : _t.receivedColor,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(r),
          topRight: Radius.circular(r),
          bottomLeft: Radius.circular(mine ? r : 4),
          bottomRight: Radius.circular(mine ? 4 : r),
        ),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 15 * _t.fontScale,
              color: mine ? ThemeSettings.onColor(_t.sentColor) : Colors.white)),
    );
  }

  Widget _themes() {
    return SizedBox(
      height: 104,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: ThemeSettings.presets.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final p = ThemeSettings.presets[i];
          final selected = _t.presetId == p.id;
          return GestureDetector(
            onTap: () => _t.applyPreset(p),
            child: Column(
              children: [
                Container(
                  width: 70,
                  height: 76,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: p.base,
                    border: Border.all(color: selected ? Colors.white : Colors.white24, width: selected ? 2.5 : 1),
                    gradient: p.wallpaper == WallpaperKind.live
                        ? LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [p.accent.withOpacity(0.35), p.base],
                          )
                        : null,
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 8, top: 14, right: 22,
                        child: Container(
                          height: 14,
                          decoration: BoxDecoration(
                            color: ThemeSettings.lift(p.base, 0.12),
                            borderRadius: BorderRadius.circular(7),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 22, top: 36, right: 8,
                        child: Container(
                          height: 14,
                          decoration: BoxDecoration(
                            color: p.sent ?? p.accent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                        ),
                      ),
                      if (p.wallpaper == WallpaperKind.live)
                        const Positioned(
                          right: 6, bottom: 6,
                          child: Icon(Icons.auto_awesome_rounded, size: 14, color: Colors.white70),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(p.name,
                    style: TextStyle(
                        fontSize: 11.5,
                        color: selected ? Colors.white : AppTheme.textSecondary,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
              ],
            ),
          );
        },
      ),
    );
  }

  static const _quickAccents = [
    Color(0xFF0D9488), Color(0xFF3B82F6), Color(0xFF8B5CF6), Color(0xFFEC4899),
    Color(0xFFF43F5E), Color(0xFFF97316), Color(0xFFEAB308), Color(0xFF22C55E),
  ];

  Widget _accent() {
    final custom = !_quickAccents.any((c) => c.value == _t.accent.value);
    return _card(
      child: Column(
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final c in _quickAccents)
                _swatch(c, selected: c.value == _t.accent.value, onTap: () => _t.setAccent(c)),
              _swatch(
                custom ? _t.accent : Colors.transparent,
                selected: custom,
                onTap: () => _pickColor(
                  title: 'Accent colour',
                  current: _t.accent,
                  onPicked: _t.setAccent,
                ),
                child: custom
                    ? null
                    : const Icon(Icons.colorize_rounded, size: 20, color: Colors.white70),
              ),
            ],
          ),
          const Divider(height: 24),
          _colorRow(
            'Background colour',
            _t.base,
            () => _pickColor(title: 'Background colour', current: _t.base, onPicked: _t.setBase),
            onReset: () => _t.setBase(Colors.black),
            isDefault: _t.base.value == Colors.black.value,
          ),
        ],
      ),
    );
  }

  Widget _bubbles() {
    return _card(
      child: Column(
        children: [
          _colorRow(
            'Your messages',
            _t.sentColor,
            () => _pickColor(
              title: 'Your message colour',
              current: _t.sentColor,
              onPicked: _t.setSent,
              onReset: () => _t.setSent(null),
            ),
            onReset: () => _t.setSent(null),
            isDefault: _t.sent == null,
          ),
          _colorRow(
            'Their messages',
            _t.receivedColor,
            () => _pickColor(
              title: 'Their message colour',
              current: _t.receivedColor,
              onPicked: _t.setReceived,
              onReset: () => _t.setReceived(null),
            ),
            onReset: () => _t.setReceived(null),
            isDefault: _t.received == null,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Text('Roundness', style: TextStyle(color: Colors.white, fontSize: 14.5)),
              Expanded(
                child: Slider(
                  value: _t.radius,
                  min: 6,
                  max: 28,
                  onChanged: _t.setRadius,
                ),
              ),
            ],
          ),
          Row(
            children: [
              const Text('Text size', style: TextStyle(color: Colors.white, fontSize: 14.5)),
              Expanded(
                child: Slider(
                  value: _t.fontScale,
                  min: 0.85,
                  max: 1.35,
                  onChanged: _t.setFontScale,
                ),
              ),
              Text('${(_t.fontScale * 100).round()}%',
                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chrome() {
    return _card(
      child: Column(
        children: [
          _colorRow(
            'Header',
            _t.headerColor,
            () => _pickColor(
              title: 'Header colour',
              current: _t.headerColor,
              onPicked: _t.setHeader,
              onReset: () => _t.setHeader(null),
            ),
            onReset: () => _t.setHeader(null),
            isDefault: _t.header == null,
          ),
          _colorRow(
            'Menus, sheets and cards',
            _t.cardColor,
            () => _pickColor(
              title: 'Menu colour',
              current: _t.cardColor,
              onPicked: _t.setMenu,
              onReset: () => _t.setMenu(null),
            ),
            onReset: () => _t.setMenu(null),
            isDefault: _t.menu == null,
          ),
          _colorRow(
            'Buttons',
            _t.buttonColor,
            () => _pickColor(
              title: 'Button colour',
              current: _t.buttonColor,
              onPicked: _t.setButton,
              onReset: () => _t.setButton(null),
            ),
            onReset: () => _t.setButton(null),
            isDefault: _t.button == null,
          ),
        ],
      ),
    );
  }

  Widget _kindChip(String label, IconData icon, WallpaperKind kind, VoidCallback onTap) {
    final selected = _t.wallpaper == kind;
    return ChoiceChip(
      avatar: Icon(icon, size: 17, color: selected ? ThemeSettings.onColor(AppTheme.primary) : Colors.white70),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppTheme.primary,
      labelStyle: TextStyle(color: selected ? ThemeSettings.onColor(AppTheme.primary) : Colors.white),
      backgroundColor: AppTheme.surfaceRaised,
      side: BorderSide(color: AppTheme.border),
      showCheckmark: false,
    );
  }

  Widget _wallpaperPicker() {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _kindChip('None', Icons.block_rounded, WallpaperKind.none,
                  () => _t.setWallpaper(WallpaperKind.none)),
              _kindChip('Colour', Icons.palette_rounded, WallpaperKind.color, () {
                _t.setWallpaper(WallpaperKind.color, _t.accent.withOpacity(1).value.toString());
              }),
              _kindChip('Gradient', Icons.gradient_rounded, WallpaperKind.gradient,
                  () => _t.setWallpaper(WallpaperKind.gradient, ThemeSettings.gradients.first.id)),
              _kindChip('Photo', Icons.image_rounded, WallpaperKind.image, () async {
                if (!await _t.pickPhoto() && _t.wallpaper != WallpaperKind.image) return;
              }),
              _kindChip('Live', Icons.auto_awesome_rounded, WallpaperKind.live,
                  () => _t.setWallpaper(WallpaperKind.live, ThemeSettings.lives.first.id)),
            ],
          ),
          const SizedBox(height: 16),
          if (_t.wallpaper == WallpaperKind.color) _colorWallpaper(),
          if (_t.wallpaper == WallpaperKind.gradient) _gradientGrid(),
          if (_t.wallpaper == WallpaperKind.image) _photoControls(),
          if (_t.wallpaper == WallpaperKind.live) _liveGrid(),
          if (_t.hasWallpaper) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Dim', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                Expanded(
                  child: Slider(value: _t.dim, min: 0, max: 0.85, onChanged: _t.setDim),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _colorWallpaper() {
    final v = int.tryParse(_t.wallpaperValue);
    final color = v == null ? _t.accent : Color(v);
    return _colorRow(
      'Background colour',
      color,
      () => _pickColor(
        title: 'Wallpaper colour',
        current: color,
        onPicked: (c) => _t.setWallpaper(WallpaperKind.color, c.value.toString()),
      ),
    );
  }

  Widget _gradientGrid() {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final g in ThemeSettings.gradients)
          GestureDetector(
            onTap: () => _t.setWallpaper(WallpaperKind.gradient, g.id),
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 90,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: _t.wallpaperValue == g.id ? Colors.white : Colors.white24,
                        width: _t.wallpaperValue == g.id ? 2.5 : 1),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: g.colors,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(g.name, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _photoControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _t.pickPhoto,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: Text(_t.imagePath == null ? 'Choose a photo' : 'Choose a different photo'),
        ),
        Row(
          children: [
            const Text('Blur', style: TextStyle(color: Colors.white, fontSize: 14.5)),
            Expanded(child: Slider(value: _t.blur, min: 0, max: 20, onChanged: _t.setBlur)),
          ],
        ),
      ],
    );
  }

  Widget _liveGrid() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 12,
          children: [
            for (final l in ThemeSettings.lives)
              GestureDetector(
                onTap: () => _t.setWallpaper(WallpaperKind.live, l.id),
                child: Column(
                  children: [
                    Container(
                      width: 78,
                      height: 108,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: _t.wallpaperValue == l.id ? Colors.white : Colors.white24,
                            width: _t.wallpaperValue == l.id ? 2.5 : 1),
                      ),
                      child: _LiveThumb(id: l.id, playing: _t.wallpaperValue == l.id && _t.animate),
                    ),
                    const SizedBox(height: 4),
                    Text(l.name, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _t.animate,
          onChanged: _t.setAnimate,
          title: const Text('Animate', style: TextStyle(color: Colors.white, fontSize: 14.5)),
          subtitle: const Text('Turn off to save battery. Shows a still picture.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffold,
      appBar: AppBar(
        backgroundColor: AppTheme.header,
        title: const Text('Customisation'),
        actions: [
          TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
        scrollable: true,
                  title: const Text('Reset everything?'),
                  content: const Text('Colours, background, bubbles and text size go back to the default look.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
                  ],
                ),
              );
              if (ok == true) _t.reset();
            },
            child: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
        children: [
          _preview(),
          const SizedBox(height: 22),
          _section('Themes', child: _themes()),
          _section('Accent colour', hint: 'Buttons, links and highlights.', child: _accent()),
          _section('Header, menus and buttons',
              hint: 'Top bars, pop-ups, cards and buttons. Each follows the theme until you pick a colour.',
              child: _chrome()),
          _section('Messages', child: _bubbles()),
          _section('Background', hint: 'Shown behind every screen in the app.', child: _wallpaperPicker()),
        ],
      ),
    );
  }
}

/// The current background, drawn inside a box.
class _PreviewBackground extends StatelessWidget {
  const _PreviewBackground();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: ThemeSettings().base),
        Builder(builder: (context) {
          final t = ThemeSettings();
          switch (t.wallpaper) {
            case WallpaperKind.live:
              return _LiveThumb(id: t.wallpaperValue, playing: t.animate, cover: true);
            case WallpaperKind.color:
              final v = int.tryParse(t.wallpaperValue);
              return v == null ? const SizedBox.shrink() : ColoredBox(color: Color(v));
            case WallpaperKind.gradient:
              final g = t.gradient;
              return g == null
                  ? const SizedBox.shrink()
                  : DecoratedBox(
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
              return path == null
                  ? const SizedBox.shrink()
                  : Image.file(File(path), fit: BoxFit.cover);
            case WallpaperKind.none:
              return const SizedBox.shrink();
          }
        }),
        if (ThemeSettings().hasWallpaper && ThemeSettings().dim > 0)
          ColoredBox(color: Colors.black.withOpacity(ThemeSettings().dim)),
      ],
    );
  }
}

/// A scene drawn small. Only the selected one animates, so the grid is cheap.
class _LiveThumb extends StatefulWidget {
  final String id;
  final bool playing;
  final bool cover;
  const _LiveThumb({required this.id, required this.playing, this.cover = false});

  @override
  State<_LiveThumb> createState() => _LiveThumbState();
}

class _LiveThumbState extends State<_LiveThumb> {
  final _still = ValueNotifier<double>(11);
  bool _attached = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_LiveThumb old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.playing && !_attached) {
      LiveClock.instance.attach();
      _attached = true;
    } else if (!widget.playing && _attached) {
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
    final clock = widget.playing ? LiveClock.instance.seconds : _still;
    return RepaintBoundary(
      child: CustomPaint(
        painter: livePainter(widget.id, clock, ThemeSettings().accent),
        size: Size.infinite,
      ),
    );
  }
}
