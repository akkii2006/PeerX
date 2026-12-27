import 'dart:math' as math;
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'pz_edit.dart';
import 'pz_face.dart';
import 'pz_fx.dart';
import 'pz_theme.dart';

class _Lens {
  final String label;
  final CameraDescription? cam; // null: the same camera, zoomed
  final double zoom;
  const _Lens(this.label, this.cam, this.zoom);
}

/// Which row of the camera's choices is showing.
enum PzPick { looks, fun, face }

/// The PeerZ camera: front and back, the phone's own lenses (0.5x, 1x, 2x),
/// live looks, live fun effects (where the phone can), live face lenses,
/// photo with a tap, video with a hold.
class PzCameraPage extends StatefulWidget {
  final bool active; // only the visible page may hold the camera
  final String? replyTo; // a friend to send the result to straight away
  final double bottomInset; // room taken at the bottom by bars
  final double topInset; // room taken at the top by a header
  final VoidCallback? onClose; // shows an X
  const PzCameraPage({super.key, required this.active, this.replyTo, this.bottomInset = 0, this.topInset = 0, this.onClose});
  @override
  State<PzCameraPage> createState() => _PzCameraPageState();
}

class _PzCameraPageState extends State<PzCameraPage> with WidgetsBindingObserver {
  List<CameraDescription> _all = const [];
  CameraController? _c;
  bool _front = false;
  FlashMode _flash = FlashMode.off;
  int _look = 0, _fx = 0, _lens = 0;
  PzPick _pick = PzPick.looks;
  double _min = 1, _max = 1, _zoom = 1, _baseZoom = 1;
  bool _pinching = false;
  List<_Lens> _lenses = const [];
  int _lensIdx = 0;
  bool _busy = false, _denied = false, _recording = false;
  bool _holding = false; // a finger is down on the shutter
  bool _videoMode = false; // tap to start, tap again to stop
  final _recWatch = Stopwatch();
  Offset? _focus;
  Timer? _focusHide, _recTick;
  int _recSecs = 0;
  ui.FragmentShader? _shader;
  bool _streaming = false, _detecting = false;
  List<PzFace> _faces = const [];
  DateTime _lastDetect = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _liveFx => ui.ImageFilter.isShaderFilterSupported && _shader != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loadFxShader().then((s) => mounted ? setState(() => _shader = s) : null);
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(PzCameraPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) _stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.inactive && _recording) return; // a pulled-down panel must not cut a video
    if (s == AppLifecycleState.inactive || s == AppLifecycleState.paused) {
      if (_recording) _endVideo(keep: false);
      _stop();
    } else if (s == AppLifecycleState.resumed && widget.active) {
      _start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusHide?.cancel();
    _recTick?.cancel();
    final c = _c;
    _c = null;
    _streaming = false;
    c?.dispose();
    super.dispose();
  }

  Future<void> _stop() async {
    final c = _c;
    _c = null;
    _streaming = false;
    _faces = const [];
    if (mounted) setState(() {});
    try {
      await c?.dispose();
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_busy || _c != null) return;
    _busy = true;
    try {
      if (_all.isEmpty) _all = await availableCameras();
      if (_all.isEmpty) {
        _denied = true;
        return;
      }
      _buildLenses();
      await _open(_lenses[_lensIdx].cam ?? _lenses.first.cam!);
    } on CameraException catch (e) {
      final code = e.code.toLowerCase();
      _denied = code.contains('access') || code.contains('denied') || code.contains('permission');
    } catch (_) {
      _denied = true;
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  void _buildLenses() {
    var dir = _front ? CameraLensDirection.front : CameraLensDirection.back;
    var cams = _all.where((c) => c.lensDirection == dir).toList();
    if (cams.isEmpty) {
      _front = !_front;
      dir = _front ? CameraLensDirection.front : CameraLensDirection.back;
      cams = _all.where((c) => c.lensDirection == dir).toList();
      if (cams.isEmpty) cams = _all;
    }
    final lenses = <_Lens>[];
    CameraDescription? pick(CameraLensType t) => cams.where((c) => c.lensType == t).firstOrNull;
    final wide = pick(CameraLensType.wide) ?? cams.first;
    final ultra = _front ? null : pick(CameraLensType.ultraWide);
    final tele = _front ? null : pick(CameraLensType.telephoto);
    if (ultra != null) lenses.add(_Lens('.5', ultra, 1));
    lenses.add(_Lens('1', wide, 1));
    if (tele != null) lenses.add(_Lens('2', tele, 1));
    _lenses = lenses;
    _lensIdx = lenses.indexWhere((l) => l.label == '1');
  }

  Future<void> _open(CameraDescription d) async {
    final old = _c;
    _c = null;
    _streaming = false;
    await old?.dispose();
    final c = CameraController(
      d,
      ResolutionPreset.high,
      enableAudio: true,
      // Live face lenses read the frames: each phone wants its own kind.
      imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.nv21,
    );
    await c.initialize();
    // An iPad turned the other way round: follow it.
    var lastTurn = c.value.deviceOrientation;
    c.addListener(() {
      if (c.value.deviceOrientation != lastTurn) {
        lastTurn = c.value.deviceOrientation;
        if (mounted && _c == c) setState(() {});
      }
    });
    // Photos come out upright, selfies included.
    try {
      await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
    } catch (_) {}
    try {
      await c.setFlashMode(_front ? FlashMode.off : _flash);
    } catch (_) {}
    _min = await c.getMinZoomLevel();
    _max = await c.getMaxZoomLevel();
    _zoom = _min.clamp(1.0, _max);
    try {
      await c.setZoomLevel(_zoom);
    } catch (_) {}
    _c = c;
    // Phones that reach below 1x on the same camera (Android): offer it.
    if (!_front && _min < 1 && !_lenses.any((l) => l.label == '.5')) {
      _lenses = [_Lens('.5', null, _min), ..._lenses];
      _lensIdx = _lenses.indexWhere((l) => l.label == '1');
    }
    if (!_front && _max >= 2 && !_lenses.any((l) => l.label == '2')) _lenses = [..._lenses, const _Lens('2', null, 2)];
    if (_lens != 0) await _startStream();
    if (mounted) setState(() {});
  }

  // ── Live face lenses ──────────────────────────────────────────────────────

  Future<void> _startStream() async {
    final c = _c;
    if (c == null || _streaming || _recording) return;
    try {
      await c.startImageStream((img) {
        if (_detecting || _lens == 0) return;
        if (DateTime.now().difference(_lastDetect).inMilliseconds < 90) return;
        _detecting = true;
        _lastDetect = DateTime.now();
        facesInFrame(img, c).then((f) {
          _detecting = false;
          if (mounted && _streaming) setState(() => _faces = smoothFaces(_faces, f));
        });
      });
      _streaming = true;
    } catch (_) {}
  }

  Future<void> _stopStream() async {
    final c = _c;
    if (c == null || !_streaming) return;
    _streaming = false;
    try {
      await c.stopImageStream();
    } catch (_) {}
    _faces = const [];
  }

  Future<void> _setLens(int i) async {
    setState(() => _lens = i);
    if (i == 0) {
      await _stopStream();
    } else {
      await _startStream();
    }
    if (mounted) setState(() {});
  }

  // ── Controls ──────────────────────────────────────────────────────────────

  Future<void> _flip() async {
    if (_busy || _recording) return;
    HapticFeedback.selectionClick();
    _front = !_front;
    _busy = true;
    try {
      _buildLenses();
      await _open(_lenses[_lensIdx].cam ?? _lenses.first.cam!);
    } catch (_) {} finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _pickLens(int i) async {
    if (_busy || _recording || i == _lensIdx) return;
    HapticFeedback.selectionClick();
    final l = _lenses[i];
    _busy = true;
    try {
      if (l.cam != null && l.cam != _c?.description) {
        await _open(l.cam!);
      } else {
        final z = l.zoom.clamp(_min, _max);
        await _c?.setZoomLevel(z);
        _zoom = z;
      }
      _lensIdx = i;
    } catch (_) {} finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _toggleFlash() async {
    final c = _c;
    if (c == null || _front) return;
    HapticFeedback.selectionClick();
    final next = _flash == FlashMode.off ? FlashMode.auto : (_flash == FlashMode.auto ? FlashMode.always : FlashMode.off);
    try {
      await c.setFlashMode(next);
      setState(() => _flash = next);
    } catch (_) {}
  }

  Future<void> _tapFocus(TapUpDetails d, Size box) async {
    final c = _c;
    if (c == null) return;
    final p = Offset((d.localPosition.dx / box.width).clamp(0, 1), (d.localPosition.dy / box.height).clamp(0, 1));
    setState(() => _focus = d.localPosition);
    _focusHide?.cancel();
    _focusHide = Timer(const Duration(milliseconds: 900), () => mounted ? setState(() => _focus = null) : null);
    try {
      await c.setFocusPoint(p);
      await c.setExposurePoint(p);
    } catch (_) {}
  }

  Future<void> _shoot() async {
    final c = _c;
    if (c == null || c.value.isTakingPicture || _busy) return;
    HapticFeedback.mediumImpact();
    try {
      await _stopStream();
      final x = await c.takePicture();
      if (!mounted) return;
      await _edit(File(x.path), false);
    } catch (_) {
      if (_lens != 0) await _startStream();
    }
  }

  Future<void> _startVideo() async {
    final c = _c;
    if (c == null || _recording || _busy || c.value.isRecordingVideo) return;
    _busy = true;
    try {
      await _stopStream();
      await c.startVideoRecording();
      HapticFeedback.mediumImpact();
      _recWatch
        ..reset()
        ..start();
      if (!mounted) return;
      setState(() { _recording = true; _recSecs = 0; });
      _recTick?.cancel();
      _recTick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        final s = _recWatch.elapsed.inSeconds;
        setState(() => _recSecs = s);
        if (_recWatch.elapsedMilliseconds >= _maxVideoMs) _endVideo();
      });
    } catch (_) {
      if (_lens != 0) await _startStream();
    } finally {
      _busy = false;
    }
    // The finger came off before the camera had started: stop right away.
    if (_recording && !_holding && !_videoMode) _endVideo();
  }

  static const _maxVideoMs = 20000;

  Future<void> _endVideo({bool keep = true}) async {
    final c = _c;
    if (c == null || !_recording) return;
    _recording = false;
    _recTick?.cancel();
    _recWatch.stop();
    final ms = _recWatch.elapsedMilliseconds;
    if (mounted) setState(() {});
    try {
      final x = await c.stopVideoRecording();
      if (!mounted || !keep) return;
      if (ms < 700) {
        // An accidental touch.
        if (_lens != 0) await _startStream();
        return;
      }
      await _edit(File(x.path), true);
    } catch (_) {
      if (mounted && _lens != 0) await _startStream();
    }
  }

  void _shutterTap() {
    if (_recording) {
      _endVideo();
    } else if (_videoMode) {
      _startVideo();
    } else {
      _shoot();
    }
  }

  Future<void> _library() async {
    try {
      final x = await ImagePicker().pickMedia();
      if (x == null || !mounted) return;
      final p = x.path.toLowerCase();
      await _edit(File(x.path), p.endsWith('.mp4') || p.endsWith('.mov'), fromLibrary: true);
    } catch (_) {}
  }

  Future<void> _edit(File f, bool video, {bool fromLibrary = false}) async {
    await _stop();
    if (!mounted) return;
    final sent = await Navigator.of(context).push<bool>(PageRouteBuilder<bool>(
      opaque: true,
      pageBuilder: (_, __, ___) => PzEditPage(file: f, video: video, mirror: _front && !fromLibrary, look: _look, fx: _fx, lens: fromLibrary ? 0 : _lens, replyTo: widget.replyTo),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
    if (!mounted) return;
    // Opened from a chat: done once it is sent.
    if (sent == true && widget.onClose != null) {
      widget.onClose!();
      return;
    }
    if (widget.active) _start();
  }

  // ── Layout ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final mq = MediaQuery.of(context);
    final railTop = mq.padding.top + (widget.topInset > 0 ? widget.topInset : 8);
    return Container(
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        if (c != null && c.value.isInitialized) _preview(c) else _placeholder(),
        if (widget.onClose != null)
          Positioned(top: mq.padding.top + 8, left: 12, child: _round(CupertinoIcons.xmark, widget.onClose!)),
        // Side rail: flip and flash, below any header.
        Positioned(
          top: railTop,
          right: 12,
          child: Column(children: [
            _round(CupertinoIcons.camera_rotate_fill, _flip),
            if (!_front) ...[
              const SizedBox(height: 10),
              _round(_flash == FlashMode.off ? CupertinoIcons.bolt_slash_fill : (_flash == FlashMode.auto ? CupertinoIcons.bolt_badge_a_fill : CupertinoIcons.bolt_fill), _toggleFlash, on: _flash != FlashMode.off),
            ],
          ]),
        ),
        if (_recording)
          Positioned(
            top: mq.padding.top + 14,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: kHot, borderRadius: BorderRadius.circular(100)),
                child: Text('0:${_recSecs.toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        // Bottom: lenses, choices, shutter. Kept above any bar below it.
        Positioned(
          left: 0,
          right: 0,
          bottom: widget.bottomInset + 12,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_lenses.length > 1 && !_recording) _lensRow(),
            if (!_recording) ...[
              const SizedBox(height: 12),
              _pickRow(),
              const SizedBox(height: 8),
              _options(),
            ],
            if (_recording) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(_videoMode ? 'Tap to stop' : 'Let go to stop', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, shadows: [Shadow(blurRadius: 6, color: Colors.black54)]))),
            const SizedBox(height: 10),
            _shutterRow(),
          ]),
        ),
      ]),
    );
  }

  /// iPhone and iPad: the picture follows the screen. When the screen turns
  /// sideways (an iPad, or with rotation on) the camera is told to shoot that
  /// way too, so the preview and the photo stay upright.
  DeviceOrientation _wantedLock(CameraController c, bool wide) {
    if (!wide) return DeviceOrientation.portraitUp;
    final d = c.value.deviceOrientation;
    if (d == DeviceOrientation.landscapeLeft || d == DeviceOrientation.landscapeRight) return d;
    final locked = c.value.lockedCaptureOrientation;
    if (locked == DeviceOrientation.landscapeLeft || locked == DeviceOrientation.landscapeRight) return locked!;
    return DeviceOrientation.landscapeLeft;
  }

  bool _relocking = false;

  void _syncLock(CameraController c, bool wide) {
    final want = _wantedLock(c, wide);
    if (c.value.lockedCaptureOrientation == want || _relocking) return;
    _relocking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (_c == c && c.value.isInitialized && !c.value.isRecordingVideo) await c.lockCaptureOrientation(_wantedLock(c, wide));
      } catch (_) {}
      _relocking = false;
      if (mounted) setState(() {});
    });
  }

  Widget _preview(CameraController c) {
    final ratio = c.value.aspectRatio; // the camera's long side over its short side
    return LayoutBuilder(builder: (context, box) {
      final boxSize = Size(box.maxWidth, box.maxHeight);
      // A sideways screen on iPhone/iPad: the camera shoots sideways too, and
      // its picture is already upright, so it is shown as it is.
      final wide = Platform.isIOS && boxSize.width > boxSize.height;
      if (Platform.isIOS) _syncLock(c, wide);
      final lockedWide = Platform.isIOS && (c.value.lockedCaptureOrientation == DeviceOrientation.landscapeLeft || c.value.lockedCaptureOrientation == DeviceOrientation.landscapeRight);
      final uw = lockedWide ? 1000.0 * ratio : 1000.0;
      final uh = lockedWide ? 1000.0 : 1000.0 * ratio;
      Widget view = ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: uw, height: uh, child: Platform.isIOS ? c.buildPreview() : CameraPreview(c)),
        ),
      );
      if (_fx != 0 && _liveFx) {
        _shader!
          ..setFloat(2, pzFx[_fx].mode.toDouble())
          ..setFloat(3, 0);
        view = ImageFiltered(imageFilter: ui.ImageFilter.shader(_shader!), child: view);
      }
      if (_look != 0) view = ColorFiltered(colorFilter: pzLooks[_look].filter, child: view);
      // Faces are found in the upright frame; map them onto the filled screen.
      final scale = (boxSize.width / uw) > (boxSize.height / uh) ? boxSize.width / uw : boxSize.height / uh;
      final dx = (boxSize.width - uw * scale) / 2, dy = (boxSize.height - uh * scale) / 2;
      final mirror = _front && Platform.isAndroid; // iPhone frames come mirrored already
      Offset map(Offset p, Size s) {
        final x = p.dx * uw * scale + dx;
        return Offset(mirror ? s.width - x : x, p.dy * uh * scale + dy);
      }

      return GestureDetector(
        onScaleStart: (_) => _baseZoom = _zoom,
        onScaleEnd: (_) {
          if (_pinching) setState(() => _pinching = false);
        },
        onScaleUpdate: (d) async {
          if (d.pointerCount < 2) return;
          final z = (_baseZoom * d.scale).clamp(_min, _max);
          _zoom = z;
          // The zoom number shows while pinching.
          setState(() => _pinching = true);
          try {
            await c.setZoomLevel(z);
          } catch (_) {}
        },
        onTapUp: (d) => _tapFocus(d, boxSize),
        onDoubleTap: _flip,
        child: Stack(fit: StackFit.expand, children: [
          view,
          if (_lens != 0) CustomPaint(painter: PzLensPainter(lens: _lens, faces: _faces, map: map)),
          if (_pinching)
            Center(
              child: Container(
                key: const ValueKey('pz-zoom-level'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(100)),
                child: Text('${(_zoom * (_lenses.isNotEmpty ? _lensFactor(_lenses[_lensIdx].label) : 1)).toStringAsFixed(1)}x', style: TextStyle(color: kGold, fontWeight: FontWeight.w900, fontSize: 17)),
              ),
            ),
          if (_fx != 0 && !_liveFx)
            Positioned(
              top: MediaQuery.of(context).padding.top + 60,
              left: 0,
              right: 0,
              child: const Center(child: Text('Shows after the shot', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700))),
            ),
          if (_focus != null)
            Positioned(
              left: _focus!.dx - 30,
              top: _focus!.dy - 30,
              child: Container(width: 60, height: 60, decoration: BoxDecoration(border: Border.all(color: kGold, width: 2), borderRadius: BorderRadius.circular(14))),
            ),
        ]),
      );
    });
  }

  Widget _placeholder() => Center(
        child: _denied
            ? Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(CupertinoIcons.camera_fill, color: Colors.white54, size: 44),
                  const SizedBox(height: 14),
                  const Text('Allow the camera', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: openAppSettings, style: FilledButton.styleFrom(backgroundColor: kGold, foregroundColor: Colors.black), child: const Text('Open settings')),
                ]),
              )
            : const CupertinoActivityIndicator(color: Colors.white),
      );

  Widget _round(IconData icon, VoidCallback onTap, {bool on = false}) => GestureDetector(
        onTap: onTap,
        child: Container(width: 42, height: 42, decoration: BoxDecoration(color: on ? kGold : Colors.black38, shape: BoxShape.circle), child: Icon(icon, color: on ? Colors.black : Colors.white, size: 20)),
      );

  Widget _lensRow() => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(100)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < _lenses.length; i++)
            GestureDetector(
              onTap: () => _pickLens(i),
              child: Container(
                width: 38,
                height: 38,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i == _lensIdx ? Colors.white24 : Colors.transparent, shape: BoxShape.circle),
                // Ultrawide, normal and telephoto, drawn instead of 0.5x, 1x, 2x.
                child: Semantics(
                  label: switch (_lenses[i].label) { '.5' => 'Ultrawide', '2' => 'Telephoto', _ => 'Normal' },
                  child: CustomPaint(key: ValueKey('pz-lens-${_lenses[i].label}'), size: const Size(22, 22), painter: _LensIcon(_lenses[i].label, i == _lensIdx ? kGold : Colors.white)),
                ),
              ),
            ),
        ]),
      );

  Widget _pickRow() => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final p in PzPick.values)
          GestureDetector(
            onTap: () => setState(() => _pick = p),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(color: _pick == p ? Colors.white : Colors.black38, borderRadius: BorderRadius.circular(100)),
              child: Text(switch (p) { PzPick.looks => 'Looks', PzPick.fun => 'Fun', PzPick.face => 'Face' }, style: TextStyle(color: _pick == p ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            ),
          ),
      ]);

  Widget _options() {
    final face = _pick == PzPick.face;
    final count = switch (_pick) { PzPick.looks => pzLooks.length, PzPick.fun => pzFx.length, PzPick.face => pzLenses.length };
    String label(int i) => switch (_pick) { PzPick.looks => pzLooks[i].name, PzPick.fun => pzFx[i].name, PzPick.face => pzLenses[i].emoji };
    final selected = switch (_pick) { PzPick.looks => _look, PzPick.fun => _fx, PzPick.face => _lens };
    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: count,
        itemBuilder: (_, i) {
          final on = i == selected;
          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              switch (_pick) {
                case PzPick.looks:
                  setState(() => _look = i);
                case PzPick.fun:
                  setState(() => _fx = i);
                case PzPick.face:
                  _setLens(i);
              }
            },
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: EdgeInsets.symmetric(horizontal: face ? 9 : 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? kGold : Colors.black45, borderRadius: BorderRadius.circular(100)),
              child: Text(label(i), style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: face ? 20 : 13)),
            ),
          );
        },
      ),
    );
  }

  Widget _shutterRow() => Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        GestureDetector(
          onTap: _recording ? null : _library,
          child: Opacity(
            opacity: _recording ? 0.3 : 1,
            child: Container(width: 46, height: 46, decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white54)), child: const Icon(CupertinoIcons.photo_on_rectangle, color: Colors.white, size: 22)),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _shutterTap,
          onLongPressStart: (_) {
            if (_recording || _videoMode) return;
            _holding = true;
            _startVideo();
          },
          onLongPressEnd: (_) {
            _holding = false;
            if (_recording && !_videoMode) _endVideo();
          },
          onLongPressCancel: () {
            _holding = false;
            if (_recording && !_videoMode) _endVideo();
          },
          child: SizedBox(
            width: 96,
            height: 96,
            child: Stack(alignment: Alignment.center, children: [
              if (_recording)
                SizedBox(
                  width: 94,
                  height: 94,
                  child: CircularProgressIndicator(value: (_recWatch.elapsedMilliseconds / _maxVideoMs).clamp(0.0, 1.0), strokeWidth: 4, color: kHot, backgroundColor: Colors.white24),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: _recording ? 78 : 76,
                height: _recording ? 78 : 76,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _recording ? Colors.transparent : (_videoMode ? kHot : Colors.white), width: 5)),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  decoration: BoxDecoration(shape: _recording ? BoxShape.rectangle : BoxShape.circle, borderRadius: _recording ? BorderRadius.circular(14) : null, color: _recording || _videoMode ? kHot : Colors.white24),
                  margin: EdgeInsets.all(_recording ? 14 : 0),
                ),
              ),
            ]),
          ),
        ),
        GestureDetector(
          onTap: _recording
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  setState(() => _videoMode = !_videoMode);
                },
          child: Opacity(
            opacity: _recording ? 0.3 : 1,
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: _videoMode ? kHot : Colors.black38, shape: BoxShape.circle, border: Border.all(color: _videoMode ? kHot : Colors.white54)),
              child: Icon(_videoMode ? CupertinoIcons.videocam_fill : CupertinoIcons.camera_fill, color: Colors.white, size: 22),
            ),
          ),
        ),
      ]);
}

/// How much each lens zooms compared with the normal one.
double _lensFactor(String label) => switch (label) { '.5' => 0.5, '2' => 2, _ => 1 };

/// The lens buttons: a wide fan for ultrawide, a lens for normal, a narrow
/// cone for telephoto.
class _LensIcon extends CustomPainter {
  final String kind;
  final Color color;
  _LensIcon(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final line = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.8..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    final eye = Offset(w / 2, h * 0.82);
    Path fan(double spread) {
      final len = h * 0.72;
      final a0 = -math.pi / 2 - spread / 2;
      return Path()
        ..moveTo(eye.dx, eye.dy)
        ..lineTo(eye.dx + len * math.cos(a0), eye.dy + len * math.sin(a0))
        ..arcTo(Rect.fromCircle(center: eye, radius: len), a0, spread, false)
        ..close();
    }
    switch (kind) {
      case '.5':
        canvas.drawPath(fan(math.pi * 0.78), line);
        canvas.drawCircle(eye, 1.8, fill);
      case '2':
        canvas.drawPath(fan(math.pi * 0.2), line);
        canvas.drawCircle(eye, 1.8, fill);
        canvas.drawCircle(Offset(w / 2, h * 0.18), 2.2, line..strokeWidth = 1.4);
      default:
        canvas.drawCircle(Offset(w / 2, h / 2), w * 0.4, line);
        canvas.drawCircle(Offset(w / 2, h / 2), w * 0.16, fill);
    }
  }

  @override
  bool shouldRepaint(_LensIcon old) => old.kind != kind || old.color != color;
}
