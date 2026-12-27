import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/identity/identity_service.dart';
import '../../core/identity/identity_vault.dart';
import '../../core/relay/relay_service.dart';
import '../../core/server/server_registry.dart';
import '../../main.dart' show navigatorKey;
import 'package:drift/drift.dart' show Value;
import '../../core/lock/app_lock.dart';
import '../../core/settings/settings_service.dart';
import '../../core/wallet/contacts_qr.dart';
import '../../core/wallet/transfer_qr.dart';
import '../../core/wallet/wallet_auth.dart';
import '../../core/wallet/wallet_keys.dart';
import '../../core/wallet/wallet_service.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../peerz/pz_store.dart';
import 'qr_scan_page.dart';

const _screen = MethodChannel('peerx/call');

void _secure(bool on) {
  if (!Platform.isAndroid) return;
  AppLock.instance.secureScreen(on);
}

/// Closes the app so it starts again with the new ID.
Future<void> _restart(BuildContext context, String message) async {
  await showCupertinoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => CupertinoAlertDialog(
      title: const Text('Done'),
      content: Padding(padding: const EdgeInsets.only(top: 4), child: Text(message)),
      actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => exit(0), child: const Text('Close PeerX'))],
    ),
  );
}

/// The new phone has taken over this PeerX ID: this phone gets a fresh,
/// empty one so the two never fight over it.
Future<void> autoResetAfterMove() async {
  RelayService().disarmMoveWatch();
  RelayService().disconnect();
  await IdentityService().regenerate();
  await PeerZ.instance.forgetAccount();
  await _wipeChats();
  var ctx = navigatorKey.currentContext;
  var walletGone = false;
  if (WalletKeys.instance.hasWallet && ctx != null && ctx.mounted) {
    final remove = await showConfirm(
      ctx,
      title: 'Remove the wallet here?',
      message: 'Your wallet moved to your new phone. Keep 24 words saved, then remove it from this phone so only one phone can spend.',
      confirm: 'Remove wallet',
      destructive: true,
    );
    if (remove) {
      await WalletService.instance.removeWallet();
      walletGone = true;
    }
    ctx = navigatorKey.currentContext;
  }
  if (ctx != null && ctx.mounted) {
    await _restart(ctx, 'Your PeerX moved to your new phone. This phone now has a new, empty PeerX ID.${walletGone ? ' The wallet was removed from this phone.' : ''} Open PeerX again.');
  } else {
    exit(0);
  }
}

Future<void> _wipeChats() async {
  for (final t in database.allTables) {
    await database.delete(t).go();
  }
}

// ── Show the QR on the old phone ─────────────────────────────────────────────

/// Shows a QR with the wallet phrase and the PeerX ID. Asks for Face ID first.
Future<void> showMoveToPhone(BuildContext context) async {
  if (!await WalletAuth.confirm('Show the code for your new phone')) return;
  if (context.mounted) pushPage(context, const MoveToPhonePage());
}

class MoveToPhonePage extends StatefulWidget {
  const MoveToPhonePage({super.key});

  @override
  State<MoveToPhonePage> createState() => _MoveToPhonePageState();
}

class _MoveToPhonePageState extends State<MoveToPhonePage> {
  String? _data;
  int _left = 90;
  Timer? _timer;
  int _step = 0; // 0: ID and wallet, 1: contacts
  List<String> _frames = const [];
  int _frame = 0;
  int _contactCount = 0;
  Timer? _cycle;

  @override
  void initState() {
    super.initState();
    _secure(true);
    _build();
    _loadContacts();
    // Once the new phone starts using this PeerX ID, this phone resets itself.
    RelayService().armMoveWatch(const Duration(minutes: 30), autoResetAfterMove);
    _cycle = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (mounted && _step == 1 && _frames.length > 1 && _left > 0) setState(() => _frame = (_frame + 1) % _frames.length);
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_left > 0) _left--;
        if (_left == 0) _data = null; // the code doesn't stay on screen
      });
    });
  }

  Future<void> _build() async {
    final priv = await IdentityService().privateKeyB64();
    if (priv == null || !mounted) return;
    final peerz = await PeerZ.instance.exportAccount();
    if (!mounted) return;
    setState(() {
      _data = buildTransfer(
        peerz: peerz,
        phrase: WalletKeys.instance.phrase,
        servers: ServerRegistry.instance.enabledUrls,
        identity: StoredIdentity(deviceId: IdentityService().deviceId, publicKey: IdentityService().publicKey, privateKey: priv),
      );
    });
  }

  Future<void> _loadContacts() async {
    final rows = await database.contactsDao.getHandshakeContacts();
    final list = <MovedContact>[];
    for (final c in rows) {
      if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) continue;
      list.add(MovedContact(c.deviceId, c.publicKey, c.nickname ?? SettingsService().peerName(c.deviceId) ?? ''));
    }
    if (!mounted) return;
    setState(() {
      _contactCount = list.length;
      _frames = list.isEmpty ? const [] : buildContactFrames(list);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _cycle?.cancel();
    _secure(false);
    super.dispose();
  }

  Future<void> _again() async {
    if (!await WalletAuth.confirm('Show the code again')) return;
    setState(() => _left = 90);
    await _build();
    await _loadContacts();
  }

  Future<void> _reset() async {
    final yes = await showConfirm(
      context,
      title: 'Reset this phone?',
      message: 'Only do this after the new phone has scanned the code. This phone gets a new PeerX ID and its chats are erased.',
      confirm: 'Reset',
      destructive: true,
    );
    if (!yes || !mounted) return;
    RelayService().disconnect();
    await IdentityService().regenerate();
    await PeerZ.instance.forgetAccount();
    await _wipeChats();
    if (WalletKeys.instance.hasWallet) await WalletService.instance.removeWallet();
    if (mounted) await _restart(context, 'This phone has a new PeerX ID. Open PeerX again.');
  }

  Widget _qr() {
    if (_left == 0) return Padding(padding: const EdgeInsets.all(Space.xl), child: Text('Hidden', style: PxType.headline.copyWith(color: Colors.black54)));
    if (_step == 0) {
      return _data == null ? const CupertinoActivityIndicator() : QrImageView(data: _data!, size: 250, backgroundColor: Colors.white, errorCorrectionLevel: QrErrorCorrectLevel.M);
    }
    if (_frames.isEmpty) return Padding(padding: const EdgeInsets.all(Space.xl), child: Text('No contacts to move', textAlign: TextAlign.center, style: PxType.headline.copyWith(color: Colors.black54)));
    return QrImageView(data: _frames[_frame % _frames.length], size: 250, backgroundColor: Colors.white, errorCorrectionLevel: QrErrorCorrectLevel.L);
  }

  String _caption() {
    if (_left == 0) return 'The code is hidden';
    if (_step == 1 && _frames.isNotEmpty) return '$_contactCount contacts, part ${(_frame % _frames.length) + 1} of ${_frames.length}. Hides in $_left s';
    return 'Hides in $_left s';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: const PxTopBar(title: Text('Move to a new phone')),
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: _step,
                onValueChanged: (v) => setState(() => _step = v ?? 0),
                children: const {0: Text('1  ID and wallet'), 1: Text('2  Contacts')},
              ),
            ),
          ),
          const SizedBox(height: Space.l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl),
            child: Text(
              _step == 0
                  ? 'On the new phone, open PeerX, go to You, Privacy, Move from another phone, and scan this code.'
                  : 'Then scan this one too. It moves your contacts, not your chats. It changes every second, so keep the camera on it.',
              textAlign: TextAlign.center,
              style: PxType.subhead.copyWith(color: c.secondaryLabel),
            ),
          ),
          const SizedBox(height: Space.xl),
          Center(
            child: Container(
              width: 280,
              height: 280,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.card)),
              child: _qr(),
            ),
          ),
          const SizedBox(height: Space.m),
          Center(child: Text(_caption(), style: PxType.footnote.copyWith(color: c.secondaryLabel))),
          if (_left == 0)
            Padding(padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, 0), child: PxButton('Show again', style: PxButtonStyle.tinted, onPressed: _again)),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.m),
            child: Text('Anyone who scans this code controls your money and your PeerX ID. Keep it private.', textAlign: TextAlign.center, style: PxType.footnote.copyWith(color: c.destructive)),
          ),
          PxSection(footer: 'This phone resets itself once the new phone starts using your PeerX ID. You can also reset it now.', children: [
            PxRow(title: 'Reset this phone', destructive: true, onTap: _reset),
          ]),
        ],
      ),
    );
  }
}

// ── Scan the QR on the new phone ─────────────────────────────────────────────

/// Scans the code from the old phone and takes over its wallet and PeerX ID.
Future<void> scanToMoveHere(BuildContext context) async {
  final raw = await Navigator.of(context).push<String>(
    CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrScanPage(hint: 'Scan the code on your old phone')),
  );
  if (raw == null || !context.mounted) return;
  final t = parseTransfer(raw);
  if (t == null) {
    showToast(context, 'That is not a PeerX move code');
    return;
  }
  final yes = await showConfirm(
    context,
    title: 'Move here?',
    message: 'This phone becomes your old phone: the same PeerX ID${t.phrase != null ? ' and wallet' : ''}. Chats and contacts on this phone will be erased.',
    confirm: 'Move here',
    destructive: true,
  );
  if (!yes || !context.mounted) return;
  RelayService().disconnect();
  final ok = await IdentityService().importIdentity(t.identity);
  if (!ok) {
    if (context.mounted) showToast(context, 'The code is damaged');
    return;
  }
  await _wipeChats();
  if (t.peerz != null) {
    await PeerZ.instance.importAccount(t.peerz!);
  } else {
    await PeerZ.instance.forgetAccount();
  }
  for (final u in t.servers) {
    await ServerRegistry.instance.ensure(u);
  }
  if (t.phrase != null) {
    await WalletKeys.instance.save(t.phrase!);
    await WalletService.instance.removeWalletShares();
  }
  Haptics.success();
  var contactsMoved = 0;
  if (context.mounted) {
    final more = await showConfirm(
      context,
      title: 'Move your contacts too?',
      message: 'On the old phone, open the Contacts step and scan that code. It cycles through a few parts.',
      confirm: 'Scan contacts',
      cancel: 'Skip',
    );
    if (more && context.mounted) contactsMoved = await _scanContacts(context);
  }
  if (context.mounted) {
    await _restart(
      context,
      contactsMoved > 0
          ? 'Your PeerX ID${t.phrase != null ? ', wallet' : ''} and $contactsMoved contacts moved here. Open PeerX again.'
          : 'Your PeerX ID${t.phrase != null ? ' and wallet' : ''} moved here. Open PeerX again. Your contacts will find you.',
    );
  }
}

/// Collects the contact frames and adds the contacts. Returns how many.
Future<int> _scanContacts(BuildContext context) async {
  final got = await Navigator.of(context).push<({Map<int, String> parts, int total})>(
    CupertinoPageRoute(fullscreenDialog: true, builder: (_) => const QrCollectPage(hint: 'Scan the contacts code on your old phone')),
  );
  if (got == null || !context.mounted) return 0;
  final list = assembleContacts(got.parts, got.total);
  if (list == null) {
    showToast(context, 'The contacts code was damaged');
    return 0;
  }
  for (final c in list) {
    await database.contactsDao.upsertContact(ContactsCompanion(
      deviceId: Value(c.deviceId),
      nickname: Value(c.name.isEmpty ? null : c.name),
      publicKey: Value(c.publicKey),
      status: const Value('saved'),
      createdAt: Value(DateTime.now().millisecondsSinceEpoch),
    ));
  }
  return list.length;
}
