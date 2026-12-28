import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/auth/auth_store.dart';
import '../../core/auth/otp.dart';
import '../../core/cloud/cloud_store.dart';
import '../../core/lock/app_lock.dart';
import '../../core/settings/settings_service.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/page.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../money/qr_scan_page.dart';

/// Opens the authenticator (after Face ID / fingerprint / passcode).
Future<void> openAuthenticator(BuildContext context, {String? scanned}) async {
  if (!await confirmUnlessLocked('Open Authenticator')) return;
  if (!context.mounted) return;
  await pushPage(context, AuthenticatorPage(scanned: scanned));
}

/// What a scanned setup code adds. Null if it isn't one.
List<OtpAccount>? otpFromScan(String raw) {
  final one = parseOtpAuth(raw, AuthStore.newId());
  if (one != null) return [one];
  return parseGoogleMigration(raw, AuthStore.newId);
}

const _colors = [Color(0xFF3D7BFF), Color(0xFF30D158), Color(0xFFFF9F0A), Color(0xFFFF375F), Color(0xFF5E5CE6), Color(0xFF64D2FF), Color(0xFFBF5AF2), Color(0xFFFF6B35)];

class AuthenticatorPage extends StatefulWidget {
  final String? scanned;
  const AuthenticatorPage({super.key, this.scanned});
  @override
  State<AuthenticatorPage> createState() => _AuthenticatorPageState();
}

class _AuthenticatorPageState extends State<AuthenticatorPage> {
  AuthStore get _s => AuthStore.instance;
  Timer? _tick;
  String _query = '';
  bool _editing = false;
  List<String>? _order;
  Timer? _clearClip;

  @override
  void initState() {
    super.initState();
    AppLock.instance.secureScreen(true, key: 'auth');
    unawaited(_s.start());
    // Redraws once a second while open (codes and their rings).
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    if (widget.scanned != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _addScanned(widget.scanned!));
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    AppLock.instance.secureScreen(false, key: 'auth');
    super.dispose();
  }

  Future<void> _addScanned(String raw) async {
    final list = otpFromScan(raw);
    if (list == null || list.isEmpty) {
      showToast(context, "That isn't a sign-in code");
      return;
    }
    final n = await _s.add(list);
    if (!mounted) return;
    Haptics.success();
    showToast(context, n == 0 ? 'Already added' : (n == 1 ? 'Added' : 'Added $n'));
  }

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Point at the setup code')));
    if (raw != null && mounted) await _addScanned(raw);
  }

  Future<void> _enterKey() async {
    final a = await showModalBottomSheet<OtpAccount>(context: context, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (_) => const _KeySheet());
    if (a == null || !mounted) return;
    await _s.add([a]);
    if (mounted) showToast(context, 'Added');
  }

  Future<void> _add() => showActions(context, actions: [
        PxAction('Scan QR code', _scan),
        PxAction('Enter setup key', _enterKey),
        PxAction('Import from another app', () async {
          await showConfirm(context, title: 'Import from another app', message: 'In your other authenticator app: Transfer accounts › Export. Then scan the code it shows.', confirm: 'Scan', cancel: 'Cancel').then((ok) => ok ? _scan() : null);
        }),
      ]);

  void _copy(OtpAccount a, String code) {
    Clipboard.setData(ClipboardData(text: code));
    Haptics.tick();
    showToast(context, 'Copied');
    // Gone from the clipboard after a minute (if it's still the code).
    _clearClip?.cancel();
    _clearClip = Timer(const Duration(seconds: 60), () async {
      final now = await Clipboard.getData('text/plain');
      if (now?.text == code) await Clipboard.setData(const ClipboardData(text: ''));
    });
  }

  Future<void> _rowMenu(OtpAccount a) => showActions(context, title: a.title, actions: [
        PxAction('Rename', () async {
          final v = await showTextInput(context, title: 'Name', initial: a.issuer.isNotEmpty ? a.issuer : a.label, maxLength: 60);
          if (v != null && v.trim().isNotEmpty) await _s.update(a.copy(issuer: v.trim()));
        }),
        PxAction('Reorder', () => setState(() {
              _editing = true;
              _order = null;
            })),
        PxAction('Delete', () async {
          final ok = await showConfirm(context, title: 'Delete ${a.title}?', message: "You won't be able to sign in with this code any more.", confirm: 'Delete', destructive: true);
          if (ok) await _s.remove(a.id);
        }, destructive: true),
      ]);

  Future<String?> _password({required bool twice}) async {
    final p1 = TextEditingController(), p2 = TextEditingController();
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(twice ? 'Choose a password' : 'Password'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(children: [
            CupertinoTextField(key: const ValueKey('auth-pw-1'), controller: p1, obscureText: true, placeholder: 'Password', autofocus: true),
            if (twice) ...[const SizedBox(height: 8), CupertinoTextField(key: const ValueKey('auth-pw-2'), controller: p2, obscureText: true, placeholder: 'Again')],
          ]),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    );
    final v = p1.text;
    final again = p2.text;
    p1.dispose();
    p2.dispose();
    if (ok != true || v.isEmpty) return null;
    if (twice && v != again) {
      if (mounted) showToast(context, "Those don't match");
      return null;
    }
    if (twice && v.length < 8) {
      if (mounted) showToast(context, 'At least 8 characters');
      return null;
    }
    return v;
  }

  Future<void> _backup() async {
    final pw = await _password(twice: true);
    if (pw == null || !mounted) return;
    final bytes = await _s.backup(pw);
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/PeerX Authenticator.peerxauth');
    await f.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
    await SettingsService().putString('auth_backed_up', '${DateTime.now().millisecondsSinceEpoch}');
    if (mounted) setState(() {});
  }

  Future<void> _restore() async {
    final r = await FilePicker.pickFiles(type: FileType.any, withData: true);
    final data = r?.files.firstOrNull?.bytes;
    if (data == null || !mounted) return;
    final pw = await _password(twice: false);
    if (pw == null || !mounted) return;
    final list = await _s.readBackup(Uint8List.fromList(data), pw);
    if (!mounted) return;
    if (list == null) {
      showToast(context, 'Wrong password, or not a PeerX backup');
      return;
    }
    final n = await _s.add(list);
    if (mounted) showToast(context, n == 0 ? 'Nothing new' : 'Restored $n');
  }

  Future<void> _sendToNewPhone() async {
    final raw = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Point at the code on your new phone')));
    if (raw == null || !mounted) return;
    final err = await _s.send(raw);
    if (!mounted) return;
    if (err != null) {
      showToast(context, err);
    } else {
      Haptics.success();
      showToast(context, 'Sent to your new phone');
    }
  }

  Future<void> _getFromOldPhone() async {
    try {
      final r = await _s.receive();
      if (!mounted) return;
      final got = Completer<List<OtpAccount>?>();
      unawaited(r.codes.then(got.complete));
      final list = await showModalBottomSheet<List<OtpAccount>?>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          unawaited(got.future.then((l) {
            if (ctx.mounted) Navigator.pop(ctx, l);
          }));
          final c = ctx.px;
          return Container(
            padding: EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, MediaQuery.of(ctx).padding.bottom + Space.xl),
            decoration: BoxDecoration(color: c.groupedBackground, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('On your old phone: Authenticator › ⋯ › Move to new phone', textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              const SizedBox(height: Space.l),
              Container(color: Colors.white, padding: const EdgeInsets.all(10), child: QrImageView(data: r.code, size: 220)),
              const SizedBox(height: Space.l),
              const CupertinoActivityIndicator(),
            ]),
          );
        },
      );
      if (!mounted || list == null) return;
      final n = await _s.add(list);
      if (mounted) showToast(context, n == 0 ? 'Nothing new' : 'Moved $n');
    } catch (_) {
      if (mounted) showToast(context, "Can't reach PeerX");
    }
  }

  Future<void> _more() => showActions(context, actions: [
        PxAction(_s.synced ? 'Back up to a file' : 'Back up', _backup),
        PxAction('Restore from a file', _restore),
        PxAction('Move to new phone', _sendToNewPhone),
        PxAction('Get from old phone', _getFromOldPhone),
        PxAction('Settings', () => pushPage(context, const AuthSettingsPage())),
      ]);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final all = _s.accounts;
        final q = _query.toLowerCase();
        final list = q.isEmpty ? all : all.where((a) => a.issuer.toLowerCase().contains(q) || a.label.toLowerCase().contains(q)).toList();
        final now = _s.now;
        final notBackedUp = !_s.synced && all.isNotEmpty && SettingsService().rawString('auth_backed_up') == null;
        return Scaffold(
          backgroundColor: c.groupedBackground,
          appBar: PxTopBar(
            title: const Text('Authenticator'),
            actions: _editing
                ? [CupertinoButton(padding: const EdgeInsets.only(right: Space.m), onPressed: () => setState(() => _editing = false), child: const Text('Done'))]
                : [
                    CupertinoButton(key: const ValueKey('auth-more'), padding: const EdgeInsets.symmetric(horizontal: 6), onPressed: _more, child: const Icon(CupertinoIcons.ellipsis_circle)),
                    CupertinoButton(key: const ValueKey('auth-add'), padding: const EdgeInsets.only(right: Space.m, left: 4), onPressed: _add, child: const Icon(CupertinoIcons.add)),
                  ],
          ),
          body: all.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.xxl),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(CupertinoIcons.lock_shield, size: 64, color: c.tertiaryLabel),
                      const SizedBox(height: Space.m),
                      Text('No codes yet', style: PxType.headline.copyWith(color: c.label)),
                      const SizedBox(height: Space.xl),
                      PxButton('Scan QR code', key: const ValueKey('auth-scan'), icon: CupertinoIcons.qrcode_viewfinder, onPressed: _scan),
                      const SizedBox(height: Space.s),
                      PxButton('More ways to add', style: PxButtonStyle.plain, onPressed: _add),
                    ]),
                  ),
                )
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
                    child: CupertinoSearchTextField(key: const ValueKey('auth-search'), onChanged: (v) => setState(() => _query = v)),
                  ),
                  if (notBackedUp)
                    GestureDetector(
                      onTap: _backup,
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
                        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: 10),
                        decoration: BoxDecoration(color: c.warning.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: c.warning),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Not backed up', style: PxType.subhead.copyWith(color: c.warning, fontWeight: FontWeight.w600))),
                          Text('Back up', style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ),
                  Expanded(
                    child: _editing
                        ? Builder(builder: (context) {
                            // Shown in the new order at once; saved behind.
                            final ids = all.map((x) => x.id).toSet();
                            final order = (_order ?? const <String>[]).where(ids.contains).toList();
                            for (final x in all) {
                              if (!order.contains(x.id)) order.add(x.id);
                            }
                            final byId = {for (final x in all) x.id: x};
                            final shown = [for (final id in order) byId[id]!];
                            return ReorderableListView.builder(
                              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xxl),
                              buildDefaultDragHandles: false,
                              itemCount: shown.length,
                              onReorder: (from, to) {
                                Haptics.tick();
                                final l = [...shown];
                                final x = l.removeAt(from);
                                l.insert(to > from ? to - 1 : to, x);
                                setState(() => _order = [for (final y in l) y.id]);
                                unawaited(_s.reorder(l));
                              },
                              itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
                                key: ValueKey(shown[i].id),
                                index: i,
                                child: _CodeRow(a: shown[i], now: now, dim: true, onTap: () {}, onMore: () {}, dragIndex: i),
                              ),
                            );
                          })
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xxl),
                            itemCount: list.length,
                            itemBuilder: (context, i) {
                              final a = list[i];
                              return _CodeRow(
                                key: ValueKey(a.id),
                                a: a,
                                now: now,
                                onTap: () => _copy(a, a.codeAt(now)),
                                onMore: () => _rowMenu(a),
                                onNext: a.hotp ? () => _s.nextHotp(a) : null,
                              );
                            },
                          ),
                  ),
                ]),
        );
      },
    );
  }
}

class _CodeRow extends StatelessWidget {
  final OtpAccount a;
  final int now;
  final bool dim;
  final VoidCallback onTap, onMore;
  final VoidCallback? onNext;
  /// Reordering: a handle to drag by (and no tap or hold of its own).
  final int? dragIndex;
  const _CodeRow({super.key, required this.a, required this.now, required this.onTap, required this.onMore, this.onNext, this.dim = false, this.dragIndex});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final code = a.codeAt(now);
    final shown = code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : (code.length == 8 ? '${code.substring(0, 4)} ${code.substring(4)}' : code);
    final left = a.secondsLeft(now);
    final ending = !a.hotp && left <= 5;
    final col = _colors[a.title.hashCode.abs() % _colors.length];
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Material(
        color: c.cell,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: dragIndex == null ? onTap : null,
          onLongPress: dragIndex == null ? onMore : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, 12, Space.s, 12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: col.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
                child: Text(a.title.isEmpty ? '?' : a.title.characters.first.toUpperCase(), style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 18)),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                  if (a.issuer.isNotEmpty && a.label.isNotEmpty) Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.secondaryLabel)),
                  const SizedBox(height: 2),
                  Text(
                    shown,
                    key: ValueKey('auth-code-${a.id}'),
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: dim ? c.secondaryLabel : (ending ? c.destructive : c.accent), fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ]),
              ),
              if (dragIndex != null)
                ReorderableDragStartListener(
                  index: dragIndex!,
                  child: Padding(padding: const EdgeInsets.all(8), child: Icon(CupertinoIcons.line_horizontal_3, color: c.secondaryLabel)),
                )
              else if (a.hotp)
                CupertinoButton(padding: const EdgeInsets.all(8), onPressed: onNext, child: Icon(CupertinoIcons.arrow_clockwise, color: c.accent))
              else
                SizedBox(
                  width: 34,
                  height: 34,
                  child: Stack(alignment: Alignment.center, children: [
                    CircularProgressIndicator(value: left / a.period, strokeWidth: 3, color: ending ? c.destructive : c.accent, backgroundColor: c.fill),
                    Text('$left', style: PxType.caption.copyWith(color: c.secondaryLabel, fontFeatures: const [FontFeature.tabularFigures()])),
                  ]),
                ),
              const SizedBox(width: 6),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Adding a code by typing its setup key.
class _KeySheet extends StatefulWidget {
  const _KeySheet();
  @override
  State<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends State<_KeySheet> {
  final _name = TextEditingController(), _account = TextEditingController(), _key = TextEditingController();
  bool _more = false, _counter = false;
  String _algo = 'SHA1';
  int _digits = 6, _period = 30;

  @override
  void dispose() {
    _name.dispose();
    _account.dispose();
    _key.dispose();
    super.dispose();
  }

  void _save() {
    final sec = base32Decode(_key.text);
    if (_name.text.trim().isEmpty) {
      showToast(context, 'Add a name');
      return;
    }
    if (sec == null || sec.length < 5) {
      showToast(context, "That key doesn't look right");
      return;
    }
    Navigator.pop(context, OtpAccount(id: AuthStore.newId(), issuer: _name.text.trim(), label: _account.text.trim(), secret: sec, algo: _algo, digits: _digits, period: _period, hotp: _counter));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget field(TextEditingController ctl, String hint, {Key? key, bool mono = false}) => Padding(
          padding: const EdgeInsets.only(bottom: Space.s),
          child: CupertinoTextField(
            key: key,
            controller: ctl,
            placeholder: hint,
            autocorrect: false,
            enableSuggestions: false,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            style: PxType.body.copyWith(color: c.label, fontFamily: mono ? 'monospace' : null),
            decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(12)),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, MediaQuery.of(context).padding.bottom + Space.l),
        decoration: BoxDecoration(color: c.groupedBackground, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Enter setup key', textAlign: TextAlign.center, style: PxType.headline.copyWith(color: c.label)),
          const SizedBox(height: Space.l),
          field(_name, 'Name (e.g. GitHub)', key: const ValueKey('auth-key-name')),
          field(_account, 'Account (optional)'),
          field(_key, 'Setup key', key: const ValueKey('auth-key-secret'), mono: true),
          CupertinoButton(padding: EdgeInsets.zero, onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer options' : 'More options')),
          if (_more) ...[
            CupertinoSlidingSegmentedControl<bool>(groupValue: _counter, children: const {false: Text('Time'), true: Text('Counter')}, onValueChanged: (v) => setState(() => _counter = v ?? false)),
            const SizedBox(height: Space.s),
            CupertinoSlidingSegmentedControl<String>(groupValue: _algo, children: const {'SHA1': Text('SHA-1'), 'SHA256': Text('SHA-256'), 'SHA512': Text('SHA-512')}, onValueChanged: (v) => setState(() => _algo = v ?? 'SHA1')),
            const SizedBox(height: Space.s),
            CupertinoSlidingSegmentedControl<int>(groupValue: _digits, children: const {6: Text('6 digits'), 8: Text('8 digits')}, onValueChanged: (v) => setState(() => _digits = v ?? 6)),
            if (!_counter) ...[
              const SizedBox(height: Space.s),
              CupertinoSlidingSegmentedControl<int>(groupValue: _period, children: const {30: Text('30 s'), 60: Text('60 s')}, onValueChanged: (v) => setState(() => _period = v ?? 30)),
            ],
          ],
          const SizedBox(height: Space.l),
          PxButton('Add', key: const ValueKey('auth-key-add'), onPressed: _save),
        ]),
      ),
    );
  }
}


/// Authenticator › Settings: where the codes are kept.
class AuthSettingsPage extends StatefulWidget {
  const AuthSettingsPage({super.key});
  @override
  State<AuthSettingsPage> createState() => _AuthSettingsPageState();
}

class _AuthSettingsPageState extends State<AuthSettingsPage> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final s = AuthStore.instance;
    final hasCloud = CloudStore.instance.loggedIn;
    final web = SettingsService().rawString('auth_web') == '1';
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PxListPage(title: 'Settings', children: [
        PxSection(
          footer: hasCloud ? null : 'Needs PeerX Cloud',
          children: [
            PxSwitchRow(
              key: const ValueKey('auth-keep-cloud'),
              title: 'Keep in Cloud',
              value: s.keepInCloud,
              onChanged: (v) async {
                if (_busy) return;
                if (!v) {
                  final ok = await showConfirm(context, title: 'Keep codes on this phone only?', message: 'The copy in PeerX Cloud is deleted. Back up to a file so you can get them back on a new phone.', confirm: 'Turn off', destructive: true);
                  if (!ok) return;
                }
                setState(() => _busy = true);
                try {
                  await s.setKeepInCloud(v);
                } catch (_) {
                  if (context.mounted) showToast(context, "Can't reach PeerX");
                }
                if (mounted) setState(() => _busy = false);
              },
            ),
            if (s.keepInCloud && hasCloud)
              PxSwitchRow(
                key: const ValueKey('auth-web'),
                title: 'Show on computer',
                value: web,
                onChanged: (v) async {
                  await SettingsService().putString('auth_web', v ? '1' : '0');
                  if (mounted) setState(() {});
                },
              ),
          ],
        ),
      ]),
    );
  }
}
