import 'package:flutter/material.dart';

/// PeerZ colours: black, white, one accent colour (green unless changed in
/// PeerZ settings), and a warm red for "new".
///
/// Light or dark, like the rest of the app: [applyPzBrightness] swaps these
/// (the camera and the story and Pzzz viewers stay dark either way).
Color kBg = const Color(0xFF0A0A0C);
Color kCard = const Color(0xFF17171B);
Color kLine = const Color(0xFF2A2A30);

/// Text and icons on those: [kFg] and fainter versions of it.
Color kFg = Colors.white;
Color kFg70 = Colors.white70, kFg60 = Colors.white60, kFg54 = Colors.white54, kFg38 = Colors.white38, kFg30 = Colors.white30, kFg24 = Colors.white24, kFg12 = Colors.white12, kFg10 = Colors.white10;
/// The camera and editor stay dark in light mode too.
const kDarkCard = Color(0xFF17171B);
Color kMuted = const Color(0x8AFFFFFF);
bool kLight = false;

void applyPzBrightness(Brightness b) {
  final light = b == Brightness.light;
  kLight = light;
  kBg = light ? const Color(0xFFF2F2F7) : const Color(0xFF0A0A0C);
  kCard = light ? const Color(0xFFFFFFFF) : const Color(0xFF17171B);
  kLine = light ? const Color(0xFFDADADF) : const Color(0xFF2A2A30);
  final ink = light ? const Color(0xFF111114) : Colors.white;
  kFg = ink;
  Color a(double o) => ink.withValues(alpha: o);
  kFg70 = a(0.70);
  kFg60 = a(0.60);
  kFg54 = a(0.54);
  kFg38 = a(0.38);
  kFg30 = a(0.30);
  kFg24 = a(0.24);
  kFg12 = a(0.12);
  kFg10 = a(0.10);
  kMuted = a(0.54);
}

/// The accent colours to choose from. The first is the default.
const pzAccents = <(String, Color)>[
  ('Green', Color(0xFF30D158)),
  ('Yellow', Color(0xFFFFD60A)),
  ('Blue', Color(0xFF4DA3FF)),
  ('Pink', Color(0xFFFF5FA2)),
  ('Orange', Color(0xFFFF9F0A)),
  ('Purple', Color(0xFFBF5AF2)),
  ('Aqua', Color(0xFF40D6E8)),
];

/// The accent colour in use now. Changed with [setPzAccent].
Color kGold = pzAccents.first.$2;

void setPzAccent(int index) => kGold = pzAccents[index.clamp(0, pzAccents.length - 1)].$2;
const kHot = Color(0xFFFF4D6D);

/// The PeerZ mark: a heavy black "PZ" on an accent-colour tile, the Z leaning forward.
class PzLogo extends StatelessWidget {
  final double size;
  final bool dim; // for an unselected tab
  const PzLogo({super.key, this.size = 30, this.dim = false});

  @override
  Widget build(BuildContext context) {
    final s = size;
    final ink = dim ? const Color(0xFF1C1C1E) : const Color(0xFF0A0A0C);
    TextStyle st(Color c) => TextStyle(fontSize: s * 0.5, fontWeight: FontWeight.w900, height: 1, color: c, letterSpacing: 0);
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        color: dim ? const Color(0xFF8E8E93) : kGold,
        borderRadius: BorderRadius.circular(s * 0.3),
      ),
      alignment: Alignment.center,
      child: MediaQuery.withNoTextScaling(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text('P', style: st(ink)),
            Transform.translate(
              offset: Offset(-s * 0.035, 0),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.skewX(-0.22),
                child: Text('Z', style: st(ink)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
