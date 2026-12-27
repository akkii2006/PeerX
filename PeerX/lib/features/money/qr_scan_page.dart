import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/wallet/contacts_qr.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';

/// A full-screen camera that hands back the first QR code it reads.
class QrScanPage extends StatefulWidget {
  final String hint;
  const QrScanPage({super.key, this.hint = 'Point at a QR code'});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  final _cam = MobileScannerController(formats: const [BarcodeFormat.qrCode], detectionSpeed: DetectionSpeed.noDuplicates);
  bool _done = false;
  bool _torch = false;

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    if (_done) return;
    for (final b in cap.barcodes) {
      final raw = b.rawValue;
      if (raw == null || raw.isEmpty) continue;
      _done = true;
      Haptics.success();
      Navigator.pop(context, raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.of(context).size.width * 0.7;
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(controller: _cam, onDetect: _onDetect),
        Center(
          child: Container(
            width: side,
            height: side,
            decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(28)),
          ),
        ),
        Positioned(
          top: top + Space.m,
          left: Space.l,
          child: PxIconButton(CupertinoIcons.xmark, color: Colors.white, background: Colors.black45, onPressed: () => Navigator.pop(context)),
        ),
        Positioned(
          top: top + Space.m,
          right: Space.l,
          child: PxIconButton(
            _torch ? CupertinoIcons.bolt_fill : CupertinoIcons.bolt_slash_fill,
            color: Colors.white,
            background: Colors.black45,
            onPressed: () {
              setState(() => _torch = !_torch);
              _cam.toggleTorch();
            },
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.of(context).padding.bottom + Space.xxxl,
          child: Text(widget.hint, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: Colors.white)),
        ),
      ]),
    );
  }
}

/// Reads a code that arrives as several QR frames, one after another, and
/// hands back the pieces once every frame has been seen.
class QrCollectPage extends StatefulWidget {
  final String hint;
  const QrCollectPage({super.key, required this.hint});

  @override
  State<QrCollectPage> createState() => _QrCollectPageState();
}

class _QrCollectPageState extends State<QrCollectPage> {
  final _cam = MobileScannerController(formats: const [BarcodeFormat.qrCode], detectionSpeed: DetectionSpeed.noDuplicates);
  final _parts = <int, String>{};
  String? _session;
  int _total = 0;
  bool _done = false;

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    if (_done) return;
    for (final b in cap.barcodes) {
      final f = parseContactFrame(b.rawValue ?? '');
      if (f == null) continue;
      if (_session != f.session) {
        _session = f.session;
        _total = f.total;
        _parts.clear();
      }
      if (_parts.containsKey(f.index)) continue;
      _parts[f.index] = f.data;
      Haptics.tick();
      setState(() {});
      if (_parts.length == _total) {
        _done = true;
        Haptics.success();
        Navigator.pop(context, (parts: Map<int, String>.of(_parts), total: _total));
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.of(context).size.width * 0.7;
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(controller: _cam, onDetect: _onDetect),
        Center(child: Container(width: side, height: side, decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 3), borderRadius: BorderRadius.circular(28)))),
        Positioned(top: top + Space.m, left: Space.l, child: PxIconButton(CupertinoIcons.xmark, color: Colors.white, background: Colors.black45, onPressed: () => Navigator.pop(context))),
        Positioned(
          left: Space.xl,
          right: Space.xl,
          bottom: MediaQuery.of(context).padding.bottom + Space.xxxl,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_total == 0 ? widget.hint : 'Got ${_parts.length} of $_total', textAlign: TextAlign.center, style: PxType.headline.copyWith(color: Colors.white)),
            if (_total > 0) ...[
              const SizedBox(height: Space.s),
              ClipRRect(borderRadius: BorderRadius.circular(100), child: LinearProgressIndicator(value: _parts.length / _total, minHeight: 6, backgroundColor: Colors.white24, color: Colors.white)),
              const SizedBox(height: Space.s),
              Text('Keep the camera on the code', style: PxType.footnote.copyWith(color: Colors.white70)),
            ],
          ]),
        ),
      ]),
    );
  }
}
