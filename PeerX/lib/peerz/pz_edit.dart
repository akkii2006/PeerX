import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'pz_avatar.dart';
import 'pz_face.dart';
import 'pz_fx.dart';
import 'pz_store.dart';
import 'pz_theme.dart';

class _Overlay {
  final String text; // a word or an emoji
  final bool emoji;
  Offset pos;
  double scale = 1;
  _Overlay(this.text, this.emoji, this.pos);
}

class _Stroke {
  final Color color;
  final List<Offset> points;
  _Stroke(this.color, this.points);
}

enum _Tab { looks, fun, face }

/// After the shot: looks, fun effects and face lenses (all shown live here),
/// text, drawing and stickers. Then send it, post it, or keep it.
/// Pops with true once it was sent.
class PzEditPage extends StatefulWidget {
  final File file;
  final bool video;
  final bool mirror; // a selfie: shown the way the preview showed it
  final int look, fx, lens;
  final String? replyTo;
  const PzEditPage({super.key, required this.file, required this.video, required this.mirror, required this.look, this.fx = 0, this.lens = 0, this.replyTo});
  @override
  State<PzEditPage> createState() => _PzEditPageState();
}

class _PzEditPageState extends State<PzEditPage> {
  final _boundary = GlobalKey();
  ui.Image? _upright, _fitted;
  ui.FragmentShader? _shader;
  Size _fittedFor = Size.zero;
  late int _look = widget.look, _fx = widget.fx, _lens = widget.lens;
  _Tab _tab = _Tab.looks;
  List<PzFace>? _faces; // found once, when a lens is first used
  bool _finding = false;
  final _overlays = <_Overlay>[];
  final _strokes = <_Stroke>[];
  bool _drawing = false;
  Color _pen = Colors.white;
  int _mode = snapOnce;
  int _secs = 5;
  bool _shots = false; // let them take screenshots
  bool _busy = false;
  double _progress = 0;
  VideoPlayerController? _video;
  bool _muted = true;

  static List<Color> get _pens => [Colors.white, kHot, Color(0xFFFF9500), kGold, Color(0xFF34C759), Color(0xFF32ADE6), Color(0xFFAF52DE), Colors.black];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.video) {
      final v = VideoPlayerController.file(widget.file);
      await v.initialize();
      await v.setLooping(true);
      await v.setVolume(0);
      await v.play();
      if (mounted) setState(() => _video = v);
      return;
    }
    // Turned the right way up (phones often store photos sideways with a
    // note saying so), and flipped for a selfie so it matches the preview.
    final upright = await FlutterImageCompress.compressWithFile(widget.file.path, minWidth: 2400, minHeight: 2400, quality: 95, autoCorrectionAngle: true, keepExif: false);
    final bytes = upright ?? await widget.file.readAsBytes();
    final frame = await (await ui.instantiateImageCodec(bytes)).getNextFrame();
    var img = frame.image;
    // Some front cameras (the newer iPhones' square one, some Androids) hand
    // back a sideways picture with nothing saying so. Find the face and turn it.
    // Only while the phone is upright: on a sideways iPad a wide selfie is right.
    if (widget.mirror && img.width > img.height && mounted && MediaQuery.maybeOrientationOf(context) != Orientation.landscape) img = await _uprightSelfie(img);
    if (widget.mirror) {
      final rec = ui.PictureRecorder();
      final cv = Canvas(rec);
      cv.translate(img.width.toDouble(), 0);
      cv.scale(-1, 1);
      cv.drawImage(img, Offset.zero, Paint());
      img = await rec.endRecording().toImage(img.width, img.height);
    }
    _shader = await loadFxShader();
    if (mounted) setState(() => _upright = img);
  }

  Future<ui.Image> _uprightSelfie(ui.Image img) async {
    var turn = Platform.isIOS ? 1 : -1; // quarter turns clockwise when no face is found
    try {
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${(await getTemporaryDirectory()).path}/pz_up_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      final faces = await facesInFile(f.path, img.width, img.height);
      unawaited(f.delete().catchError((_) => f));
      final face = faces.where((x) => x.mouth != null && (x.leftEye != null || x.rightEye != null)).firstOrNull;
      if (face != null) {
        final le = face.leftEye ?? face.rightEye!, re = face.rightEye ?? face.leftEye!;
        final eyes = Offset((le.dx + re.dx) / 2 * img.width, (le.dy + re.dy) / 2 * img.height);
        final m = Offset(face.mouth!.dx * img.width, face.mouth!.dy * img.height);
        final down = m - eyes;
        if (down.dy.abs() >= down.dx.abs()) {
          turn = down.dy > 0 ? 0 : 2;
        } else {
          turn = down.dx > 0 ? 1 : -1;
        }
      } else if (faces.isNotEmpty) {
        // A face without features: it was found, so the picture is upright enough.
        final b = faces.first.box;
        if (b.height * img.height >= b.width * img.width) turn = 0;
      }
    } catch (_) {}
    if (turn == 0) return img;
    final w = img.width.toDouble(), h = img.height.toDouble();
    final side = turn.isOdd;
    final ow = side ? img.height : img.width, oh = side ? img.width : img.height;
    final rec = ui.PictureRecorder();
    final cv = Canvas(rec);
    cv.translate(ow / 2, oh / 2);
    cv.rotate(turn * 3.141592653589793 / 2);
    cv.drawImage(img, Offset(-w / 2, -h / 2), Paint()..filterQuality = FilterQuality.high);
    return rec.endRecording().toImage(ow, oh);
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  /// The picture cut to the shape of the screen, so what you see is what is sent.
  Future<void> _fit(Size box) async {
    final img = _upright;
    if (img == null || box == _fittedFor) return;
    _fittedFor = box;
    final f = await coverCrop(img, box.width / box.height);
    if (!mounted) return;
    setState(() {
      _fitted = f;
      _faces = null;
    });
    if (_lens != 0) unawaited(_findFaces());
  }

  Future<void> _findFaces() async {
    final img = _fitted;
    if (img == null || _faces != null || _finding) return;
    _finding = true;
    try {
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${(await getTemporaryDirectory()).path}/pz_face_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      final faces = await facesInFile(f.path, img.width, img.height);
      unawaited(f.delete().catchError((_) => f));
      if (mounted) setState(() => _faces = faces);
      if (faces.isEmpty && mounted) _toast('No face found');
    } finally {
      _finding = false;
    }
  }

  Future<File?> _export() async {
    if (widget.video) return widget.file;
    try {
      final b = _boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 3);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('${(await getTemporaryDirectory()).path}/pz_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(data!.buffer.asUint8List());
      return f;
    } catch (_) {
      return null;
    }
  }

  Future<void> _keep() async {
    final f = await _export();
    if (f == null) return;
    try {
      widget.video ? await Gal.putVideo(f.path) : await Gal.putImage(f.path);
      if (mounted) _toast('Saved to Photos');
    } catch (_) {
      if (mounted) _toast('Could not save');
    }
  }

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(milliseconds: 1400), behavior: SnackBarBehavior.floating));

  Future<void> _send() async {
    final pz = PeerZ.instance;
    List<String> to;
    var story = false;
    if (widget.replyTo != null) {
      to = [widget.replyTo!];
    } else {
      final r = await showModalBottomSheet<(Set<String>, bool)>(
        context: context,
        backgroundColor: kDarkCard,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => const _SendSheet(),
      );
      if (r == null || (r.$1.isEmpty && !r.$2)) return;
      to = r.$1.toList();
      story = r.$2;
    }
    final f = await _export();
    if (f == null || !mounted) return;
    setState(() { _busy = true; _progress = 0; });
    String? err;
    if (story) err = await pz.postStory(f, onProgress: (v) => mounted ? setState(() => _progress = v * (to.isEmpty ? 1 : 0.5)) : null);
    if (err == null && to.isNotEmpty) {
      err = await pz.sendSnap(to, f, mode: _mode, secs: _secs, shots: _shots, onProgress: (v) => mounted ? setState(() => _progress = (story ? 0.5 : 0) + v * (story ? 0.5 : 1)) : null);
    }
    if (!mounted) return;
    if (err != null) {
      setState(() => _busy = false);
      _toast(err);
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(true);
  }

  Future<void> _addText() async {
    final c = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kDarkCard,
        content: TextField(controller: c, autofocus: true, maxLength: 60, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700), decoration: const InputDecoration(hintText: 'Say something', hintStyle: TextStyle(color: Colors.white38), counterText: '')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text('Add', style: TextStyle(color: kGold, fontWeight: FontWeight.w800)))],
      ),
    );
    if (t != null && t.trim().isNotEmpty && mounted) setState(() => _overlays.add(_Overlay(t.trim(), false, Offset(40, MediaQuery.of(context).size.height * 0.35))));
  }

  Future<void> _addEmoji() async {
    const emojis = ['😀', '😂', '😍', '😎', '🥳', '🤩', '😜', '🥹', '😭', '🤪', '😈', '👻', '💀', '🔥', '💯', '✨', '💖', '💥', '🎉', '🌈', '⭐', '❤️', '🍕', '🍔', '☕', '🎧', '🎮', '📸', '🌴', '🐶', '🐱', '🦄', '👑', '🕶️', '💋', '👀'];
    final e = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kDarkCard,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [for (final x in emojis) GestureDetector(onTap: () => Navigator.pop(ctx, x), child: Text(x, style: const TextStyle(fontSize: 38)))]),
        ),
      ),
    );
    if (e != null && mounted) setState(() => _overlays.add(_Overlay(e, true, Offset(MediaQuery.of(context).size.width / 2 - 36, MediaQuery.of(context).size.height * 0.4))));
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = mq.padding.top, bottom = mq.padding.bottom;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        LayoutBuilder(builder: (context, box) {
          final size = Size(box.maxWidth, box.maxHeight);
          if (!widget.video) _fit(size);
          return RepaintBoundary(
            key: _boundary,
            child: ClipRect(
              child: Stack(fit: StackFit.expand, children: [
                if (widget.video && _video != null)
                  FittedBox(fit: BoxFit.cover, child: SizedBox(width: _video!.value.size.width, height: _video!.value.size.height, child: VideoPlayer(_video!)))
                else if (_fitted != null) ...[
                  CustomPaint(painter: PzFxPainter(image: _fitted!, shader: _shader, mode: pzFx[_fx].mode, matrix: pzLooks[_look].m, mirror: false)),
                  if (_lens != 0 && _faces != null) CustomPaint(painter: PzLensPainter(lens: _lens, faces: _faces!, map: PzLensPainter.fill)),
                ] else
                  const Center(child: CupertinoActivityIndicator(color: Colors.white)),
                // Drawing.
                GestureDetector(
                  behavior: _drawing ? HitTestBehavior.opaque : HitTestBehavior.translucent,
                  onPanStart: _drawing ? (d) => setState(() => _strokes.add(_Stroke(_pen, [d.localPosition]))) : null,
                  onPanUpdate: _drawing ? (d) => setState(() => _strokes.last.points.add(d.localPosition)) : null,
                  child: CustomPaint(painter: _StrokePainter(_strokes), size: Size.infinite),
                ),
                for (final o in _overlays)
                  Positioned(
                    left: o.pos.dx,
                    top: o.pos.dy,
                    child: GestureDetector(
                      onScaleUpdate: (d) => setState(() {
                        o.pos += d.focalPointDelta;
                        if (d.pointerCount > 1) o.scale = (o.scale * d.scale).clamp(0.5, 4.0);
                      }),
                      onLongPress: () => setState(() => _overlays.remove(o)),
                      child: Transform.scale(
                        scale: o.scale,
                        child: o.emoji
                            ? Text(o.text, style: const TextStyle(fontSize: 64))
                            : Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                                child: Text(o.text, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
                              ),
                      ),
                    ),
                  ),
              ]),
            ),
          );
        }),
        // Top tools.
        Positioned(
          top: top + 8,
          left: 12,
          right: 12,
          child: Row(children: [
            _tool(CupertinoIcons.xmark, () => Navigator.pop(context)),
            const Spacer(),
            if (widget.video)
              _tool(_muted ? CupertinoIcons.speaker_slash_fill : CupertinoIcons.speaker_2_fill, () {
                setState(() => _muted = !_muted);
                _video?.setVolume(_muted ? 0 : 1);
              }),
            if (!widget.video) ...[
              _tool(CupertinoIcons.textformat, _addText),
              const SizedBox(width: 8),
              _tool(CupertinoIcons.pencil_outline, () => setState(() => _drawing = !_drawing), on: _drawing),
              const SizedBox(width: 8),
              _tool(CupertinoIcons.smiley, _addEmoji),
              if (_strokes.isNotEmpty) ...[const SizedBox(width: 8), _tool(CupertinoIcons.arrow_uturn_left, () => setState(() => _strokes.removeLast()))],
            ],
          ]),
        ),
        if (_drawing)
          Positioned(
            top: top + 62,
            left: 0,
            right: 0,
            child: SizedBox(
              height: 38,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                for (final c in _pens)
                  GestureDetector(onTap: () => setState(() => _pen = c), child: Container(width: 30, height: 30, margin: const EdgeInsets.symmetric(horizontal: 5), decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: _pen == c ? kGold : Colors.white54, width: _pen == c ? 3 : 1.5)))),
              ]),
            ),
          ),
        if (!_drawing)
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom + 10,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!widget.video) ...[
                _tabs(),
                const SizedBox(height: 8),
                _options(),
                const SizedBox(height: 12),
              ],
              _actions(),
            ]),
          ),
        if (_busy)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Container(
                  width: 200,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(color: kDarkCard, borderRadius: BorderRadius.circular(22)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Sending', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                    const SizedBox(height: 14),
                    ClipRRect(borderRadius: BorderRadius.circular(100), child: LinearProgressIndicator(value: _progress.clamp(0.0, 1.0), minHeight: 6, backgroundColor: Colors.white12, color: kGold)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _tool(IconData i, VoidCallback onTap, {bool on = false}) => GestureDetector(
        onTap: onTap,
        child: Container(width: 42, height: 42, decoration: BoxDecoration(color: on ? kGold : Colors.black45, shape: BoxShape.circle), child: Icon(i, color: on ? Colors.black : Colors.white, size: 20)),
      );

  Widget _tabs() => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final t in _Tab.values)
          GestureDetector(
            onTap: () => setState(() => _tab = t),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(color: _tab == t ? Colors.white : Colors.black45, borderRadius: BorderRadius.circular(100)),
              child: Text(switch (t) { _Tab.looks => 'Looks', _Tab.fun => 'Fun', _Tab.face => 'Face' }, style: TextStyle(color: _tab == t ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            ),
          ),
      ]);

  Widget _options() {
    final face = _tab == _Tab.face;
    final count = switch (_tab) { _Tab.looks => pzLooks.length, _Tab.fun => pzFx.length, _Tab.face => pzLenses.length };
    String label(int i) => switch (_tab) { _Tab.looks => pzLooks[i].name, _Tab.fun => pzFx[i].name, _Tab.face => pzLenses[i].emoji };
    final selected = switch (_tab) { _Tab.looks => _look, _Tab.fun => _fx, _Tab.face => _lens };
    return SizedBox(
      height: 38,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: count,
        itemBuilder: (_, i) => GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              switch (_tab) {
                case _Tab.looks:
                  _look = i;
                case _Tab.fun:
                  _fx = i;
                case _Tab.face:
                  _lens = i;
              }
            });
            if (face && i != 0) _findFaces();
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: EdgeInsets.symmetric(horizontal: face ? 9 : 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: i == selected ? kGold : Colors.black45, borderRadius: BorderRadius.circular(100)),
            child: Text(label(i), style: TextStyle(color: i == selected ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: face ? 19 : 13)),
          ),
        ),
      ),
    );
  }

  String get _modeLabel => _mode == snapOnce ? 'View once' : (_mode == snapTimer ? '${_secs}s' : 'Keep');

  /// How long they can look: once, a few seconds, or keep (only kept ones can be saved).
  void _nextMode() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_mode == snapOnce) {
        _mode = snapTimer;
        _secs = 3;
      } else if (_mode == snapTimer && _secs < 10) {
        _secs = _secs == 3 ? 5 : 10;
      } else if (_mode == snapTimer) {
        _mode = snapKeep;
      } else {
        _mode = snapOnce;
      }
    });
  }

  void _toggleShots() {
    HapticFeedback.selectionClick();
    setState(() => _shots = !_shots);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(_shots ? 'Screenshots allowed. You still hear if they take one' : 'Screenshots blocked where the phone allows it. You hear if they take one'),
      duration: const Duration(seconds: 2),
    ));
  }

  Widget _actions() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          _tool(CupertinoIcons.arrow_down_to_line, _keep),
          const SizedBox(width: 8),
          // Screenshots: blocked unless I allow them.
          GestureDetector(
            onTap: _toggleShots,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: _shots ? kGold : Colors.black45, shape: BoxShape.circle),
              child: Stack(alignment: Alignment.center, children: [
                Icon(CupertinoIcons.camera_viewfinder, color: _shots ? Colors.black : Colors.white, size: 20),
                if (!_shots) Transform.rotate(angle: -0.8, child: Container(width: 24, height: 2.2, color: Colors.white)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          // The mode takes the room it needs, and shrinks (never cuts) on a narrow phone.
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: GestureDetector(
                  onTap: _nextMode,
                  child: Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(100)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_mode == snapKeep ? CupertinoIcons.infinite : CupertinoIcons.timer, color: Colors.white, size: 17),
                      const SizedBox(width: 6),
                      Text(_modeLabel, maxLines: 1, softWrap: false, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _send,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(color: kGold, borderRadius: BorderRadius.circular(100)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Send', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 16)),
                SizedBox(width: 6),
                Icon(CupertinoIcons.paperplane_fill, color: Colors.black, size: 17),
              ]),
            ),
          ),
        ]),
      );
}

class _StrokePainter extends CustomPainter {
  final List<_Stroke> strokes;
  _StrokePainter(this.strokes);
  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final p = Paint()..color = s.color..strokeWidth = 6..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, 3, Paint()..color = s.color);
      } else {
        final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
        for (final pt in s.points.skip(1)) {
          path.lineTo(pt.dx, pt.dy);
        }
        canvas.drawPath(path, p);
      }
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}

/// Who it goes to: my story, and any friends.
class _SendSheet extends StatefulWidget {
  const _SendSheet();
  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  final _picked = <String>{};
  bool _story = false;

  @override
  Widget build(BuildContext context) {
    final pz = PeerZ.instance;
    final friends = pz.friendList;
    Widget row(Widget lead, String name, bool on, VoidCallback tap) => ListTile(
          leading: lead,
          title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          trailing: Icon(on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, color: on ? kGold : Colors.white38),
          onTap: tap,
        );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(width: 38, height: 5, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(3))),
          const Padding(padding: EdgeInsets.all(14), child: Text('Send to', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              row(Container(width: 42, height: 42, decoration: BoxDecoration(shape: BoxShape.circle, color: kGold), child: const Icon(CupertinoIcons.circle_grid_hex_fill, color: Colors.black, size: 22)), 'My story', _story, () => setState(() => _story = !_story)),
              if (friends.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Add friends to send a Pzzz', style: TextStyle(color: Colors.white54))),
              for (final f in friends) row(PzAvatar(cfg: f.avatar, size: 42), pz.nameOf(f.id), _picked.contains(f.id), () => setState(() => _picked.contains(f.id) ? _picked.remove(f.id) : _picked.add(f.id))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: (_picked.isEmpty && !_story) ? null : () => Navigator.pop(context, (_picked, _story)),
                style: FilledButton.styleFrom(backgroundColor: kGold, foregroundColor: Colors.black, disabledBackgroundColor: Colors.white12, padding: const EdgeInsets.symmetric(vertical: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100))),
                child: Text(_picked.isEmpty && !_story ? 'Pick someone' : 'Send', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
