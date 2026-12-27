import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart' show QrImage;
import 'package:share_plus/share_plus.dart';
import 'package:video_compress/video_compress.dart';
import '../design/haptics.dart';
import '../design/tokens.dart';
import '../design/widgets/lists.dart';
import '../design/widgets/nav.dart';
import '../design/widgets/page.dart';
import 'peery_codec.dart';
import 'peery_pack.dart';
import 'peery_qr.dart';
import 'package:peerx/core/worker/bg.dart';

const _native = MethodChannel('peerx/call');
void _keepAwake(bool on) => _native.invokeMethod('keepAwake', on).catchError((_) {});
void _bright(bool on) => _native.invokeMethod('brightness', on).catchError((_) {});

const _green = Color(0xFF30D158);

IconData _kindIcon(int kind) => switch (kind) {
      1 => CupertinoIcons.photo_fill,
      2 => CupertinoIcons.videocam_fill,
      3 => CupertinoIcons.archivebox_fill,
      4 => CupertinoIcons.square_stack_3d_up_fill,
      _ => CupertinoIcons.doc_fill,
    };

String _nameOf(String path) => path.split('/').last;
bool _isPhoto(String name) => PeerYItem('', name, 0).isPhoto || name.toLowerCase().endsWith('.gif');
bool _isVideo(String name) => PeerYItem('', name, 0).isVideo;

IconData _nameIcon(String n) {
  final it = PeerYItem('', n, 0);
  return _kindIcon(it.isPhoto ? 1 : (it.isVideo ? 2 : (it.isArchive ? 3 : 0)));
}

String _extOf(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 || name.length - i > 6 ? '' : name.substring(i).toLowerCase();
}

Future<void> _alert(BuildContext context, String title, String body) => showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(title: Text(title), content: Text(body), actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))]),
    );

Future<bool> _confirm(BuildContext context, String title, String body, String yes, {bool destructive = false}) async {
  final r = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: body.isEmpty ? null : Text(body),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        CupertinoDialogAction(isDestructiveAction: destructive, isDefaultAction: !destructive, onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return r == true;
}

// ── Home ─────────────────────────────────────────────────────────────────────

/// You > PeerY: send a file to a phone nearby, or receive one.
class PeerYHomePage extends StatefulWidget {
  const PeerYHomePage({super.key});
  @override
  State<PeerYHomePage> createState() => _PeerYHomePageState();
}

class _PeerYHomePageState extends State<PeerYHomePage> {
  List<PeerYInbox> _unsaved = const [];

  @override
  void initState() {
    super.initState();
    peeryTidy().then((_) => _load());
  }

  Future<void> _load() async {
    final l = await peeryUnsaved();
    if (mounted) setState(() => _unsaved = l);
  }

  Future<void> _open(Widget page, {bool fullscreen = false}) async {
    await pushPage(context, page, fullscreen: fullscreen);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return PxListPage(title: 'PeerY', children: [
      PxSection(children: [
        PxRow(
          leading: PxRowIcon(CupertinoIcons.qrcode, const Color(0xFF34C759)),
          title: 'Send',
          chevron: true,
          onTap: () => _open(const PeerYSendPage()),
        ),
        PxRow(
          leading: PxRowIcon(CupertinoIcons.qrcode_viewfinder, const Color(0xFF3D7BFF)),
          title: 'Receive',
          chevron: true,
          onTap: () => _open(const PeerYReceivePage(), fullscreen: true),
        ),
      ]),
      if (_unsaved.isNotEmpty)
        PxSection(
          header: 'Not saved yet',
          children: [
            for (final b in _unsaved)
              PxRow(
                leading: PxRowIcon(b.files.length > 1 ? CupertinoIcons.square_stack_3d_up_fill : _nameIcon(_nameOf(b.files.first.path)), const Color(0xFFFF9500)),
                title: b.files.length > 1 ? '${b.files.length} files' : _nameOf(b.files.first.path),
                value: peerySize(b.files.fold<int>(0, (a, f) => a + f.lengthSync())),
                chevron: true,
                onTap: () => _open(PeerYSavePage(inbox: b), fullscreen: true),
              ),
          ],
        ),
    ]);
  }
}

// ── Sending: choose, squeeze, prepare ───────────────────────────────────────

class PeerYSendPage extends StatefulWidget {
  const PeerYSendPage({super.key});
  @override
  State<PeerYSendPage> createState() => _PeerYSendPageState();
}

class _PeerYSendPageState extends State<PeerYSendPage> {
  final _items = <PeerYItem>[];
  final _sq = PeerYSqueeze();
  final _pass = TextEditingController();
  int _speed = 1;
  double? _photoRatio; // what a photo shrinks to at the current setting
  bool _estimating = false;
  Timer? _debounce;
  int _estToken = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _pass.dispose();
    super.dispose();
  }

  bool get _hasPhotos => _items.any((i) => i.isPhoto);
  bool get _hasVideos => _items.any((i) => i.isVideo);
  bool get _hasOther => _items.any((i) => !i.isPhoto && !i.isVideo && !i.isArchive);

  int get _original => _items.fold(0, (a, i) => a + i.size);

  /// About how big it will be after squeezing.
  int get _estimate {
    var total = 0;
    for (final i in _items) {
      if (i.isPhoto && _sq.photo < 100) {
        total += (i.size * (_photoRatio ?? 0.5)).round();
      } else if (i.isVideo && _sq.video > 0) {
        total += (i.size * PeerYSqueeze.videoCut[_sq.video]).round();
      } else {
        total += i.size;
      }
    }
    return total;
  }

  Future<void> _addPhotos() async {
    try {
      final picked = await ImagePicker().pickMultipleMedia();
      if (picked.isEmpty || !mounted) return;
      final add = <PeerYItem>[];
      var photos = _items.where((i) => i.isPhoto).length, videos = _items.where((i) => i.isVideo).length;
      for (final x in picked) {
        // The picker's own names are long codes: give them plain ones.
        var ext = _extOf(x.name);
        if (ext.isEmpty) ext = _extOf(x.path);
        final video = _isVideo('x$ext');
        final name = video ? 'PeerY video ${++videos}$ext' : 'PeerY photo ${++photos}${ext.isEmpty ? '.jpg' : ext}';
        add.add(PeerYItem(x.path, name, await File(x.path).length()));
      }
      setState(() => _items.addAll(add));
      _reestimate();
    } catch (_) {
      if (mounted) _alert(context, 'Could not add those', 'Allow PeerX to see your photos in Settings.');
    }
  }

  Future<void> _addFiles() async {
    try {
      final r = await FilePicker.pickFiles(allowMultiple: true, type: FileType.any);
      if (r == null || !mounted) return;
      final add = <PeerYItem>[];
      var n = _items.length;
      for (final f in r.files) {
        final p = f.path;
        if (p == null) continue;
        var name = f.name;
        if (name.startsWith('image_picker') || name.trim().isEmpty) name = 'PeerY file ${++n}${_extOf(name)}';
        add.add(PeerYItem(p, name, await File(p).length()));
      }
      setState(() => _items.addAll(add));
      _reestimate();
    } catch (_) {
      if (mounted) _alert(context, 'Could not add those', 'Something went wrong picking the files.');
    }
  }

  /// Squeezes the first photo at the chosen setting to learn how much smaller they get.
  void _reestimate() {
    _debounce?.cancel();
    final first = _items.where((i) => i.isPhoto).firstOrNull;
    if (first == null || _sq.photo >= 100) {
      setState(() => _photoRatio = null);
      return;
    }
    final token = ++_estToken;
    setState(() => _estimating = true);
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      double? ratio;
      try {
        final out = await FlutterImageCompress.compressWithFile(first.path, minWidth: _sq.photoSide, minHeight: _sq.photoSide, quality: _sq.photo, format: CompressFormat.jpeg, keepExif: false);
        if (out != null && first.size > 0) ratio = math.min(1.0, out.length / first.size);
      } catch (_) {}
      if (!mounted || token != _estToken) return;
      setState(() {
        _photoRatio = ratio;
        _estimating = false;
      });
    });
  }

  Future<void> _prepare() async {
    if (_items.isEmpty) return;
    final progress = ValueNotifier<(String, double)>(('Starting', 0));
    final nav = Navigator.of(context);
    showCupertinoDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: CupertinoAlertDialog(
          title: const Text('Getting ready'),
          content: ValueListenableBuilder<(String, double)>(
            valueListenable: progress,
            builder: (_, v, __) => Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(v.$1, style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 10),
                ClipRRect(borderRadius: BorderRadius.circular(100), child: LinearProgressIndicator(value: v.$2.clamp(0.0, 1.0), minHeight: 5)),
              ]),
            ),
          ),
        ),
      ),
    );
    PeerYPackage? pkg;
    String? err;
    try {
      pkg = await peeryPrepare(List.of(_items), _sq, block: peerySpeeds[_speed].block, passcode: _pass.text, onProgress: (s, f) => progress.value = (s, f));
    } catch (e) {
      err = e is FormatException ? e.message : 'Try fewer or smaller files.';
    }
    if (!mounted) {
      await pkg?.dispose();
      return;
    }
    nav.pop(); // the progress box
    if (pkg == null) {
      _alert(context, 'Could not prepare', err ?? '');
      return;
    }
    final secs = pkg.header.length / peeryRate(_speed);
    if (pkg.header.length > peeryComfortBytes) {
      final go = await _confirm(context, 'That\'s a little too big', '${peerySize(pkg.header.length)}, ${peeryTime(secs)}.', 'Send anyway');
      if (!go || !mounted) {
        await pkg.dispose();
        return;
      }
    }
    await pushPage(context, PeerYShowPage(pkg: pkg, speed: _speed), fullscreen: true);
  }

  Widget _slider(String name, double v, double min, double max, ValueChanged<double> on, String label, {int? divisions}) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
      child: Row(children: [
        SizedBox(width: 72, child: Text(name, style: PxType.body.copyWith(color: c.label))),
        Expanded(child: CupertinoSlider(value: v.clamp(min, max), min: min, max: max, divisions: divisions, activeColor: c.accent, onChanged: on)),
        SizedBox(width: 74, child: Text(label, textAlign: TextAlign.right, style: PxType.footnote.copyWith(color: c.secondaryLabel))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final est = _estimate;
    final rate = peeryRate(_speed);
    final photoLabel = _sq.photo >= 100 ? 'Original' : (_estimating || _photoRatio == null ? '${_sq.photo}%' : '≈ ${(100 * _photoRatio!).round()}% size');
    return PxListPage(title: 'Send', children: [
      PxSection(
        children: [
          for (var i = 0; i < _items.length; i++)
            PxRow(
              leading: PxRowIcon(_nameIcon(_items[i].name), const Color(0xFF34C759)),
              title: _items[i].name,
              value: peerySize(_items[i].size),
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(30, 30),
                onPressed: () {
                  setState(() => _items.removeAt(i));
                  _reestimate();
                },
                child: Icon(CupertinoIcons.minus_circle_fill, color: c.destructive, size: 22),
              ),
            ),
          PxRow(leading: PxRowIcon(CupertinoIcons.photo_on_rectangle, const Color(0xFF3D7BFF)), title: 'Add photos and videos', accentTitle: true, onTap: _addPhotos),
          PxRow(leading: PxRowIcon(CupertinoIcons.folder_fill, const Color(0xFFFF9500)), title: 'Add files', accentTitle: true, onTap: _addFiles),
        ],
      ),
      if (_hasPhotos || _hasVideos || _hasOther)
        PxSection(header: 'Compression', children: [
          if (_hasPhotos)
            _slider('Photos', _sq.photo.toDouble(), 20, 100, (v) {
              setState(() => _sq.photo = (v / 5).round() * 5);
              _reestimate();
            }, photoLabel),
          if (_hasVideos) _slider('Videos', _sq.video.toDouble(), 0, 4, (v) => setState(() => _sq.video = v.round()), PeerYSqueeze.videoNames[_sq.video], divisions: 4),
          if (_hasOther) PxSwitchRow(title: 'Pack files smaller', value: _sq.gzip, onChanged: (v) => setState(() => _sq.gzip = v)),
        ]),
      PxSection(header: 'Speed', children: [
        Padding(
          padding: const EdgeInsets.all(Space.m),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: _speed,
              children: {for (var i = 0; i < peerySpeeds.length; i++) i: Text(peerySpeeds[i].name)},
              onValueChanged: (v) {
                Haptics.tick();
                if (v != null) setState(() => _speed = v);
              },
            ),
          ),
        ),
      ]),
      PxSection(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
          child: CupertinoTextField(controller: _pass, placeholder: 'Passcode (optional)', autocorrect: false, enableSuggestions: false, padding: const EdgeInsets.symmetric(vertical: 10), decoration: null, style: PxType.body.copyWith(color: c.label)),
        ),
      ]),
      if (_items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page + 4, 0, Space.page + 4, Space.m),
          child: Text(
            '${peerySize(est)}${est < _original ? ' (was ${peerySize(_original)})' : ''} · ${peeryTime(est / rate)}',
            style: PxType.headline.copyWith(color: est > peeryComfortBytes ? const Color(0xFFFF9500) : c.label),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
        child: CupertinoButton.filled(onPressed: _items.isEmpty ? null : _prepare, borderRadius: BorderRadius.circular(14), child: const Text('Get codes ready', style: TextStyle(fontWeight: FontWeight.w700))),
      ),
    ]);
  }
}

// ── Sending: the codes ──────────────────────────────────────────────────────

class PeerYShowPage extends StatefulWidget {
  final PeerYPackage pkg;
  final int speed;
  const PeerYShowPage({super.key, required this.pkg, required this.speed});
  @override
  State<PeerYShowPage> createState() => _PeerYShowPageState();
}

class _PeerYShowPageState extends State<PeerYShowPage> {
  late final PeerYEncoder _enc = PeerYEncoder(widget.pkg.header, widget.pkg.file, key: widget.pkg.key);
  late int _fps = peerySpeeds[widget.speed].fps;
  QrImage? _img;
  Timer? _timer;
  bool _started = false, _paused = false;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _keepAwake(true);
    _bright(true);
    _img = peeryQrImage(_enc.headerText);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _enc.close();
    _keepAwake(false);
    _bright(false);
    widget.pkg.dispose();
    super.dispose();
  }

  void _start() {
    Haptics.tap();
    setState(() {
      _started = true;
      _paused = false;
    });
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(milliseconds: (1000 / _fps).round()), (_) => _tick());
  }

  void _tick() {
    if (_paused || !mounted) return;
    _ticks++;
    // The first code comes back now and then, so a phone that joins late can lock on.
    final text = _ticks % 18 == 0 ? _enc.headerText : _enc.nextText();
    setState(() => _img = peeryQrImage(text));
  }

  Future<bool> _leave() async {
    if (!_started) return true;
    return _confirm(context, 'Stop sending?', '', 'Stop', destructive: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final h = widget.pkg.header;
    final mq = MediaQuery.of(context);
    final side = math.min(mq.size.width - 32, mq.size.height * 0.52);
    final left = math.max(0, _enc.codesNeeded - _enc.sent);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _leave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: c.groupedBackground,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s, Space.s, Space.l, 0),
              child: Row(children: [
                CupertinoButton(
                  padding: const EdgeInsets.all(Space.m),
                  onPressed: () async {
                    if (await _leave() && context.mounted) Navigator.of(context).pop();
                  },
                  child: Icon(CupertinoIcons.xmark, color: c.label),
                ),
                Icon(_kindIcon(h.kind), size: 20, color: c.secondaryLabel),
                const SizedBox(width: 8),
                Expanded(child: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.headline.copyWith(color: c.label))),
                Text(peerySize(h.length), style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ]),
            ),
            const SizedBox(height: Space.m),
            Center(
              child: Container(
                width: side,
                height: side,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 18)]),
                clipBehavior: Clip.antiAlias,
                child: _img == null ? null : RepaintBoundary(child: CustomPaint(painter: PeerYQrPainter(_img!), size: Size.square(side))),
              ),
            ),
            const SizedBox(height: Space.l),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: Space.page + 4),
                child: _started ? _running(c, left) : _waiting(c),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _waiting(PxColors c) => Column(children: [
        Text('Scan this on the other phone', style: PxType.title3.copyWith(color: c.label)),
        const SizedBox(height: 4),
        Text('Press Start once it says Locked.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        const SizedBox(height: Space.l),
        SizedBox(width: double.infinity, child: CupertinoButton.filled(onPressed: _start, borderRadius: BorderRadius.circular(14), child: const Text('Start', style: TextStyle(fontWeight: FontWeight.w700)))),
      ]);

  Widget _running(PxColors c, int left) => Column(children: [
        Text(left > 0 ? '${peeryTime(left / _fps)} left' : 'Should be done', style: PxType.title3.copyWith(color: c.label)),
        const SizedBox(height: 2),
        Text(left > 0 ? 'Hold steady.' : 'Press Done when the other phone has it.', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        const SizedBox(height: Space.m),
        Row(children: [
          SizedBox(width: 64, child: Text('Speed', style: PxType.subhead.copyWith(color: c.secondaryLabel))),
          Expanded(
            child: CupertinoSlider(
              value: _fps.toDouble(),
              min: 3,
              max: 15,
              divisions: 12,
              activeColor: c.accent,
              onChanged: (v) {
                setState(() => _fps = v.round());
                _schedule();
              },
            ),
          ),
          SizedBox(width: 56, child: Text('$_fps/s', textAlign: TextAlign.right, style: PxType.footnote.copyWith(color: c.secondaryLabel))),
        ]),
        const SizedBox(height: Space.m),
        Row(children: [
          Expanded(
            child: CupertinoButton(
              color: c.cell,
              borderRadius: BorderRadius.circular(14),
              onPressed: () => setState(() => _paused = !_paused),
              child: Text(_paused ? 'Resume' : 'Pause', style: TextStyle(color: c.label, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: Space.m),
          Expanded(
            child: CupertinoButton.filled(
              borderRadius: BorderRadius.circular(14),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ]);
}

// ── Receiving ───────────────────────────────────────────────────────────────

enum _Phase { looking, receiving, finishing, failed }

class PeerYReceivePage extends StatefulWidget {
  const PeerYReceivePage({super.key});
  @override
  State<PeerYReceivePage> createState() => _PeerYReceivePageState();
}

class _PeerYReceivePageState extends State<PeerYReceivePage> {
  // Android reads at a low resolution unless asked: dense codes need more.
  final _cam = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.unrestricted,
    facing: CameraFacing.back,
    cameraResolution: Platform.isAndroid ? const Size(1920, 1080) : null,
  );
  _Phase _phase = _Phase.looking;
  PeerYHeader? _head;
  PeerYDecoder? _dec;
  Uint8List? _key;
  bool _asking = false;
  DateTime _lastGood = DateTime.now();
  Timer? _tick;
  String? _error;
  String? _strange; // something that is not a PeerY code is in view

  @override
  void initState() {
    super.initState();
    _keepAwake(true);
    _tick = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _keepAwake(false);
    _dropPart();
    _cam.dispose();
    super.dispose();
  }

  void _dropPart() {
    final dec = _dec;
    if (dec == null) return;
    dec.abandon();
    try {
      File(dec.path).deleteSync();
    } catch (_) {}
  }

  void _onDetect(BarcodeCapture cap) {
    if (_phase == _Phase.finishing || _phase == _Phase.failed) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final p = peeryParse(raw);
      if (p == null) {
        _strange = raw.startsWith(r'$') ? null : 'Not a PeerY code';
        continue;
      }
      _strange = null;
      final h = p.header;
      if (h != null) {
        if (_head == null && !_asking) _lock(h);
        continue;
      }
      final d = p.data;
      final dec = _dec;
      if (d != null && dec != null && _phase == _Phase.receiving) {
        if (dec.add(d)) _lastGood = DateTime.now();
        if (dec.done) {
          _complete();
          return;
        }
      }
    }
  }

  Future<void> _lock(PeerYHeader h) async {
    _asking = true;
    Haptics.success();
    setState(() => _head = h);
    Uint8List? key;
    if (h.encrypted) {
      key = await _askPasscode(h);
      if (key == null) {
        if (mounted) {
          setState(() {
            _head = null;
            _asking = false;
          });
        }
        return;
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = await Directory('${docs.path}/peery_in').create(recursive: true);
    final file = File('${dir.path}/${h.session.toRadixString(16)}.part');
    if (!mounted) return;
    setState(() {
      _key = key;
      _dec = PeerYDecoder(h, file);
      _phase = _Phase.receiving;
      _lastGood = DateTime.now();
      _asking = false;
    });
  }

  Future<Uint8List?> _askPasscode(PeerYHeader h) async {
    var wrong = false;
    while (mounted) {
      final ctrl = TextEditingController();
      final pass = await showCupertinoDialog<String>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(wrong ? 'Wrong passcode' : 'Passcode'),
          content: Padding(padding: const EdgeInsets.only(top: 10), child: CupertinoTextField(controller: ctrl, autofocus: true, autocorrect: false, enableSuggestions: false)),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Unlock')),
          ],
        ),
      );
      if (pass == null || pass.isEmpty) return null;
      final salt = h.salt!;
      final key = await bg(() => peeryKey(pass, salt));
      final check = peeryCheck(key);
      var same = true;
      for (var i = 0; i < 4; i++) {
        if (check[i] != h.check![i]) same = false;
      }
      if (same) return key;
      wrong = true;
    }
    return null;
  }

  Future<void> _complete() async {
    final dec = _dec, h = _head;
    if (dec == null || h == null) return;
    Haptics.success();
    setState(() => _phase = _Phase.finishing);
    try {
      await _cam.stop();
      final files = await peeryFinish(dec, h, key: _key);
      if (!mounted) return;
      _dec = null; // finished: the working file is already gone
      final inbox = PeerYInbox(files.first.parent, files, DateTime.now());
      await Navigator.of(context).pushReplacement(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PeerYSavePage(inbox: inbox)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is PeerYDamaged ? e.message : 'Could not put the file together.';
        _phase = _Phase.failed;
      });
    }
  }

  Future<void> _again() async {
    _dropPart();
    setState(() {
      _dec = null;
      _head = null;
      _key = null;
      _error = null;
      _phase = _Phase.looking;
    });
    try {
      await _cam.start();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final side = math.min(mq.size.width, mq.size.height) * 0.8;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _cam,
          onDetect: _onDetect,
          errorBuilder: (context, error) => const Center(
            child: Padding(
              padding: EdgeInsets.all(Space.xxxl),
              child: Text('Allow the camera in Settings.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16)),
            ),
          ),
        ),
        Center(
          child: IgnorePointer(
            child: Container(
              width: side,
              height: side,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(26), border: Border.all(color: _head == null ? Colors.white : _green, width: 3)),
            ),
          ),
        ),
        Positioned(
          top: mq.padding.top + Space.m,
          left: Space.l,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () async {
              if (_phase == _Phase.receiving && !await _confirm(context, 'Stop receiving?', '', 'Stop', destructive: true)) return;
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Container(width: 40, height: 40, decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(CupertinoIcons.xmark, color: Colors.white, size: 18)),
          ),
        ),
        Positioned(left: Space.l, right: Space.l, bottom: mq.padding.bottom + Space.l, child: _panel()),
      ]),
    );
  }

  Widget _panel() {
    final h = _head;
    final dec = _dec;
    Widget card(List<Widget> children) => Container(
          padding: const EdgeInsets.all(Space.l),
          decoration: BoxDecoration(color: const Color(0xE6101012), borderRadius: BorderRadius.circular(22)),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
        );
    const w = TextStyle(color: Colors.white);
    final sub = w.copyWith(color: Colors.white70, fontSize: 14);
    if (_phase == _Phase.failed) {
      return card([
        Text(_error ?? 'Something went wrong', style: w.copyWith(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: Space.m),
        SizedBox(width: double.infinity, child: CupertinoButton.filled(onPressed: _again, borderRadius: BorderRadius.circular(14), child: const Text('Start over'))),
      ]);
    }
    if (_phase == _Phase.finishing) {
      return card([
        Row(children: [
          const CupertinoActivityIndicator(color: Colors.white),
          const SizedBox(width: 12),
          Text('Finishing...', style: w.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
      ]);
    }
    if (h == null || dec == null) {
      return card([
        Text(h == null ? 'Point at the first code' : 'Locked', style: w.copyWith(fontSize: 18, fontWeight: FontWeight.w800)),
        if (_strange != null) ...[const SizedBox(height: 4), Text(_strange!, style: sub)],
      ]);
    }
    final pct = (dec.progress * 100).floor().clamp(0, 100);
    final stalled = DateTime.now().difference(_lastGood).inSeconds >= 4;
    final tooFast = dec.missRate > 0.45;
    String? hint;
    if (tooFast) {
      hint = 'Too fast. Slow the sender down.';
    } else if (stalled) {
      hint = 'Hold steady.';
    }
    return card([
      Row(children: [
        const Icon(CupertinoIcons.checkmark_seal_fill, color: _green, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: w.copyWith(fontSize: 16, fontWeight: FontWeight.w700))),
        const SizedBox(width: 8),
        Text(peerySize(h.length), style: sub),
      ]),
      const SizedBox(height: Space.m),
      ClipRRect(borderRadius: BorderRadius.circular(100), child: LinearProgressIndicator(value: dec.progress, minHeight: 8, backgroundColor: Colors.white24, color: _green)),
      const SizedBox(height: Space.s),
      Row(children: [
        Text('$pct%', style: w.copyWith(fontSize: 22, fontWeight: FontWeight.w800)),
        const Spacer(),
        if (hint != null) Text(hint, style: sub.copyWith(color: const Color(0xFFFFD60A), fontWeight: FontWeight.w600)),
      ]),
    ]);
  }
}

// ── Received: save it or throw it away ──────────────────────────────────────

/// Full screen, right after a file arrives (and from the "Not saved yet" list):
/// a look at what came, Save, or Discard. Nothing is lost by accident.
class PeerYSavePage extends StatefulWidget {
  final PeerYInbox inbox;
  const PeerYSavePage({super.key, required this.inbox});
  @override
  State<PeerYSavePage> createState() => _PeerYSavePageState();
}

class _PeerYSavePageState extends State<PeerYSavePage> {
  bool _saving = false, _saved = false;

  List<File> get _files => widget.inbox.files;

  Future<void> _save() async {
    setState(() => _saving = true);
    var failed = false;
    final others = <XFile>[];
    for (final f in _files) {
      final n = _nameOf(f.path);
      try {
        if (_isPhoto(n)) {
          await Gal.putImage(f.path);
        } else if (_isVideo(n)) {
          await Gal.putVideo(f.path);
        } else {
          others.add(XFile(f.path, name: n));
        }
      } catch (_) {
        failed = true;
      }
    }
    if (others.isNotEmpty) {
      try {
        final r = await SharePlus.instance.share(ShareParams(files: others));
        if (r.status == ShareResultStatus.dismissed) failed = true;
      } catch (_) {
        failed = true;
      }
    }
    if (!mounted) return;
    if (failed) {
      setState(() => _saving = false);
      _alert(context, 'Not all saved', 'It\'s still here. Try again.');
      return;
    }
    Haptics.success();
    await peeryMarkSaved(widget.inbox.dir);
    if (mounted) setState(() {
      _saving = false;
      _saved = true;
    });
  }

  Future<bool> _discard() async {
    if (_saved) return true;
    final ok = await _confirm(context, 'Discard?', 'This can\'t be undone.', 'Discard', destructive: true);
    if (ok) await peeryDiscard(widget.inbox.dir);
    return ok;
  }

  Widget _preview(double side) {
    final f = _files.first;
    final n = _nameOf(f.path);
    final c = context.px;
    if (_files.length == 1 && _isPhoto(n)) {
      return ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.file(f, width: side, height: side, fit: BoxFit.cover, cacheWidth: 1200, errorBuilder: (_, __, ___) => _icon(side, n)));
    }
    if (_files.length == 1 && _isVideo(n)) {
      return FutureBuilder<Uint8List?>(
        future: VideoCompress.getByteThumbnail(f.path, quality: 70),
        builder: (_, s) => s.data == null
            ? _icon(side, n)
            : ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(alignment: Alignment.center, children: [
                  Image.memory(s.data!, width: side, height: side, fit: BoxFit.cover),
                  const Icon(CupertinoIcons.play_circle_fill, color: Colors.white, size: 64),
                ]),
              ),
      );
    }
    if (_files.length > 1) {
      return SizedBox(
        width: side,
        height: side,
        child: GridView.count(
          crossAxisCount: _files.length > 4 ? 3 : 2,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final x in _files.take(9))
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _isPhoto(_nameOf(x.path))
                    ? Image.file(x, fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, __, ___) => ColoredBox(color: c.cell, child: Icon(_nameIcon(_nameOf(x.path)), color: c.secondaryLabel)))
                    : ColoredBox(color: c.cell, child: Icon(_nameIcon(_nameOf(x.path)), color: c.secondaryLabel, size: 34)),
              ),
          ],
        ),
      );
    }
    return _icon(side, n);
  }

  Widget _icon(double side, String n) {
    final c = context.px;
    return Container(width: side, height: side * 0.7, decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(20)), child: Icon(_nameIcon(n), size: 72, color: c.secondaryLabel));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final mq = MediaQuery.of(context);
    final side = math.min(mq.size.width - 48, mq.size.height * 0.45);
    final total = _files.fold<int>(0, (a, f) => a + f.lengthSync());
    final title = _files.length == 1 ? _nameOf(_files.first.path) : '${_files.length} files';
    final allMedia = _files.every((f) => _isPhoto(_nameOf(f.path)) || _isVideo(_nameOf(f.path)));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _discard() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: c.groupedBackground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(children: [
              const Spacer(),
              Icon(_saved ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.arrow_down_circle_fill, color: _green, size: 44),
              const SizedBox(height: 10),
              Text(_saved ? 'Saved' : 'Received', style: PxType.title3.copyWith(color: c.label, fontWeight: FontWeight.w800)),
              const SizedBox(height: 18),
              _preview(side),
              const SizedBox(height: 14),
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: PxType.headline.copyWith(color: c.label)),
              Text(peerySize(total), style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              const Spacer(),
              if (_saved)
                SizedBox(width: double.infinity, child: CupertinoButton.filled(onPressed: () => Navigator.of(context).pop(), borderRadius: BorderRadius.circular(14), child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700))))
              else ...[
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    onPressed: _saving ? null : _save,
                    borderRadius: BorderRadius.circular(14),
                    child: _saving ? const CupertinoActivityIndicator(color: Colors.white) : Text(allMedia ? 'Save to Photos' : 'Save', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 6),
                CupertinoButton(
                  onPressed: _saving
                      ? null
                      : () async {
                          if (await _discard() && context.mounted) Navigator.of(context).pop();
                        },
                  child: Text('Discard', style: TextStyle(color: c.destructive, fontWeight: FontWeight.w600)),
                ),
              ],
              const SizedBox(height: 8),
            ]),
          ),
        ),
      ),
    );
  }
}
