import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'dart:async';
import '../../core/identity/add_link.dart';
import '../../core/web/web_login.dart';
import '../web/web_login_pages.dart';
import '../auth/authenticator_page.dart';
import '../../core/identity/identity_service.dart';
import '../../core/relay/relay_service.dart';
import '../../core/settings/settings_service.dart';
import '../../data/db/database.dart';
import '../../design/glass.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/avatar.dart';
import '../../core/server/server_registry.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';

/// Opens the scanner; a PeerX code sends a request straight away.
Future<void> scanToAdd(BuildContext context) async {
  final target = await Navigator.of(context).push<AddTarget>(
    CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const ScanPage()),
  );
  if (target == null || !context.mounted) return;
  await sendRequestTo(context, target.deviceId, target.name, servers: target.servers);
}

/// Shared by scanning and adding by ID.
///
/// [typedByMe] is true when [name] is something I typed (a nickname), as
/// opposed to the name in their code. A nickname stays on this phone: it is
/// never passed on in a group as if it were their own name.
Future<bool> sendRequestTo(BuildContext context, String id, String? name, {List<String> servers = const [], bool typedByMe = false}) async {
  if (id == IdentityService().deviceId) {
    showToast(context, "That's your own code");
    return false;
  }
  final existing = await database.contactsDao.getContact(id);
  if (existing != null && ['active', 'saved', 'hidden'].contains(existing.status)) {
    if (context.mounted) showToast(context, 'Already in your contacts');
    return false;
  }
  if (!RelayService().isConnected) {
    if (context.mounted) showToast(context, "You're offline. Try again in a moment.");
    return false;
  }
  final s = SettingsService();
  if (name != null && name.trim().isNotEmpty) await s.setPendingNickname(id, name.trim());
  if (!typedByMe) await s.rememberPeerName(id, name);
  // Their code says which servers they use; remember it so the request can reach them.
  if (servers.isNotEmpty) await ContactServers.instance.set(id, servers);
  await RelayService().sendAddRequest(id);
  Haptics.success();
  if (context.mounted) showToast(context, 'Request sent${name == null || name.isEmpty ? '' : ' to $name'}', icon: CupertinoIcons.paperplane_fill);
  return true;
}

/// Your code for someone to scan, plus your ID to copy.
class MyCodePage extends StatelessWidget {
  const MyCodePage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final id = IdentityService().deviceId;
    final name = SettingsService().displayName;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('My code')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Space.xxl, MediaQuery.of(context).padding.top + 52 + Space.xxl, Space.xxl, Space.xxxl),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(Space.xxl, Space.xxl, Space.xxl, Space.xl),
            decoration: BoxDecoration(
              color: c.cell,
              borderRadius: BorderRadius.circular(Radii.card + 6),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(c.isDark ? 0.4 : 0.08), blurRadius: 30, offset: const Offset(0, 10))],
            ),
            child: Column(children: [
              PxAvatar(id: id, name: name.isEmpty ? 'Me' : name, size: 72),
              const SizedBox(height: Space.m),
              Text(name.isEmpty ? 'PeerX' : name, style: PxType.title2.copyWith(color: c.label)),
              const SizedBox(height: Space.xl),
              Container(
                padding: const EdgeInsets.all(Space.m),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: QrImageView(
                  data: buildAddLink(id, name, servers: ServerRegistry.instance.forInvite()),
                  size: 220,
                  backgroundColor: Colors.white,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.circle, color: Colors.black),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.circle, color: Colors.black),
                ),
              ),
              const SizedBox(height: Space.l),
              Text('Ask them to scan this with PeerX', style: PxType.footnote.copyWith(color: c.secondaryLabel)),
            ]),
          ),
          const SizedBox(height: Space.xxl),
          Text('YOUR ID', textAlign: TextAlign.center, style: PxType.caption.copyWith(color: c.secondaryLabel, letterSpacing: 0.5)),
          const SizedBox(height: Space.xs),
          Text(id.substring(0, 8).toUpperCase(), textAlign: TextAlign.center, style: PxType.title1.copyWith(color: c.label, letterSpacing: 3)),
          const SizedBox(height: 2),
          Text(id, textAlign: TextAlign.center, style: PxType.caption2.copyWith(color: c.tertiaryLabel, fontFamily: 'monospace')),
          const SizedBox(height: Space.xl),
          PxButton('Copy my ID', icon: CupertinoIcons.doc_on_doc, style: PxButtonStyle.tinted, onPressed: () {
            Clipboard.setData(ClipboardData(text: id));
            showToast(context, 'ID copied', icon: CupertinoIcons.checkmark_alt);
          }),
          const SizedBox(height: Space.s),
          PxButton('Scan their code', icon: CupertinoIcons.qrcode_viewfinder, onPressed: () => scanToAdd(context)),
        ],
      ),
    );
  }
}

/// Camera that reads a PeerX code and returns who to add.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with SingleTickerProviderStateMixin {
  final _cam = MobileScannerController(formats: const [BarcodeFormat.qrCode], detectionSpeed: DetectionSpeed.noDuplicates);
  late final AnimationController _scanLine = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat(reverse: true);
  bool _done = false;
  bool _wrong = false;
  bool _torch = false;

  void _onDetect(BarcodeCapture cap) {
    if (_done) return;
    for (final code in cap.barcodes) {
      final raw = code.rawValue;
      if (raw == null) continue;
      // A sign-in code for the authenticator (otpauth://) works here too.
      if (otpFromScan(raw) != null) {
        _done = true;
        Haptics.success();
        final nav = Navigator.of(context);
        nav.pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (nav.mounted) unawaited(openAuthenticator(nav.context, scanned: raw));
        });
        return;
      }
      // A computer's PeerX Cloud / Mail sign-in code works here too.
      final web = WebLink.parse(raw);
      if (web != null) {
        _done = true;
        Haptics.success();
        final nav = Navigator.of(context);
        nav.pop();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (nav.mounted) unawaited(approveWebLogin(nav.context, web));
        });
        return;
      }
      final t = parseAddLink(raw);
      if (t != null) {
        _done = true;
        Haptics.success();
        Navigator.pop(context, t);
        return;
      }
      if (!_wrong) {
        Haptics.warning();
        setState(() => _wrong = true);
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _wrong = false);
        });
      }
    }
  }

  @override
  void dispose() {
    _cam.dispose();
    _scanLine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = MediaQuery.of(context).size.width * 0.7;
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _cam,
          onDetect: _onDetect,
          errorBuilder: (context, error) => const Center(
            child: Padding(
              padding: EdgeInsets.all(Space.xxxl),
              child: Text('PeerX needs the camera to scan a code. Allow it in Settings.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16)),
            ),
          ),
        ),
        // Dim everything except the window.
        Positioned.fill(child: CustomPaint(painter: _HolePainter(side))),
        Center(
          child: SizedBox(
            width: side,
            height: side,
            child: Stack(children: [
              Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(32), border: Border.all(color: _wrong ? const Color(0xFFFF453A) : Colors.white, width: 3))),
              AnimatedBuilder(
                animation: _scanLine,
                builder: (context, _) => Positioned(
                  top: 20 + (side - 40) * _scanLine.value,
                  left: 24,
                  right: 24,
                  child: Container(height: 2, decoration: BoxDecoration(color: Colors.white.withOpacity(0.8), boxShadow: [BoxShadow(color: Colors.white.withOpacity(0.6), blurRadius: 12)])),
                ),
              ),
            ]),
          ),
        ),
        Positioned(
          top: top + Space.s,
          left: Space.s,
          right: Space.s,
          child: Row(children: [
            _GlassCircle(icon: CupertinoIcons.xmark, onTap: () => Navigator.pop(context)),
            const Spacer(),
            _GlassCircle(
              icon: _torch ? CupertinoIcons.bolt_fill : CupertinoIcons.bolt_slash,
              onTap: () {
                _cam.toggleTorch();
                setState(() => _torch = !_torch);
              },
            ),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: MediaQuery.of(context).padding.bottom + 60,
          child: Center(
            child: GlassSurface(
              borderRadius: BorderRadius.circular(100),
              tint: _wrong ? const Color(0xCCFF453A) : const Color(0x66000000),
              padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.m),
              child: Text(_wrong ? 'Not a PeerX code' : 'Point at a PeerX code',
                  style: PxType.subhead.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ]),
    );
  }
}

class _GlassCircle extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _GlassCircle({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(100),
          tint: const Color(0x55000000),
          child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 22)),
        ),
      );
}

/// Add someone by typing or pasting their 32-character ID.
class AddByIdPage extends StatefulWidget {
  const AddByIdPage({super.key});

  @override
  State<AddByIdPage> createState() => _AddByIdPageState();
}

class _AddByIdPageState extends State<AddByIdPage> {
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _mine = TextEditingController(text: SettingsService().displayName);
  String? _error;
  bool _busy = false;
  static final _hex = RegExp(r'^[0-9a-f]{32}$');

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _mine.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final id = _id.text.trim().toLowerCase();
    if (!_hex.hasMatch(id)) {
      setState(() => _error = 'An ID is 32 letters and numbers. Check it and try again.');
      Haptics.warning();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    if (SettingsService().displayName.isEmpty && _mine.text.trim().isNotEmpty) {
      await SettingsService().setDisplayName(_mine.text);
    }
    final ok = await sendRequestTo(context, id, _name.text, typedByMe: true);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget field(TextEditingController ctrl, String label, String hint, {Widget? suffix, bool mono = false}) => Padding(
          padding: const EdgeInsets.only(bottom: Space.l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(left: Space.l, bottom: Space.s), child: Text(label, style: PxType.footnote.copyWith(color: c.secondaryLabel))),
            TextField(
              controller: ctrl,
              style: PxType.body.copyWith(color: c.label, fontFamily: mono ? 'monospace' : null),
              decoration: InputDecoration(hintText: hint, fillColor: c.cell, suffixIcon: suffix),
            ),
          ]),
        );
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Add by ID')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Space.page, MediaQuery.of(context).padding.top + 52 + Space.xxl, Space.page, Space.xxxl),
        children: [
          field(_id, 'Their ID', '32 letters and numbers', mono: true, suffix: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            onPressed: () async {
              final d = await Clipboard.getData(Clipboard.kTextPlain);
              if (d?.text != null) setState(() => _id.text = d!.text!.trim());
            },
            child: const Text('Paste'),
          )),
          field(_name, 'Their name', 'Optional'),
          if (SettingsService().displayName.isEmpty) field(_mine, 'Your name', 'What they will see'),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.l, left: Space.l),
              child: Text(_error!, style: PxType.footnote.copyWith(color: c.destructive)),
            ),
          PxButton('Send request', icon: CupertinoIcons.paperplane_fill, busy: _busy, onPressed: _send),
          const SizedBox(height: Space.m),
          Text('They see your request and choose to accept it. Nothing is shared until they do.',
              textAlign: TextAlign.center, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
        ],
      ),
    );
  }
}


class _HolePainter extends CustomPainter {
  final double side;
  _HolePainter(this.side);

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(
      Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side),
      const Radius.circular(32),
    );
    final path = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(hole));
    canvas.drawPath(path, Paint()..color = Colors.black.withOpacity(0.55));
  }

  @override
  bool shouldRepaint(_HolePainter old) => old.side != side;
}
