import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/lock/app_lock.dart';
import '../../design/tokens.dart';
import '../../design/widgets/overlays.dart';
import 'pin_pad.dart';

/// The screen over everything while the app is locked.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pad = GlobalKey<PinPadState>();
  String _bioName = 'Fingerprint';
  bool _bioOn = false;
  bool _asking = false;
  bool _erasing = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _setUp();
  }

  Future<void> _setUp() async {
    final lock = AppLock.instance;
    final on = lock.biometrics && await lock.biometricsAvailable();
    final name = await lock.biometricName();
    if (!mounted) return;
    setState(() {
      _bioOn = on;
      _bioName = name;
    });
    _showWait();
    if (on) WidgetsBinding.instance.addPostFrameCallback((_) => _biometric());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Counts down a waiting time after too many wrong tries.
  Future<void> _showWait() async {
    final left = await AppLock.instance.waitLeft();
    if (!mounted) return;
    if (left == null) {
      _tick?.cancel();
      return;
    }
    _pad.currentState?.showError('Too many tries. Wait ${_fmt(left)}.');
    _tick?.cancel();
    _tick = Timer(const Duration(seconds: 1), _showWait);
  }

  String _fmt(Duration d) {
    final m = d.inMinutes, s = d.inSeconds % 60;
    return m > 0 ? '${m}m ${s.toString().padLeft(2, '0')}s' : '${d.inSeconds}s';
  }

  Future<void> _biometric() async {
    if (_asking || !mounted) return;
    _asking = true;
    final ok = await AppLock.instance.askBiometrics('Unlock PeerX');
    _asking = false;
    if (ok) AppLock.instance.unlocked();
  }

  Future<String?> _check(String pin) async {
    final r = await AppLock.instance.tryPin(pin);
    switch (r) {
      case PinResult.ok:
        AppLock.instance.unlocked();
        return null;
      case PinResult.waiting:
        unawaited(_showWait());
        return 'Too many tries. Wait a moment.';
      case PinResult.wrong:
        unawaited(_showWait());
        return 'Wrong PIN';
    }
  }

  Future<void> _forgot() async {
    final yes = await showConfirm(
      context,
      title: 'Erase PeerX?',
      message: 'There is no way to get a forgotten PIN back. Erasing removes all chats, contacts and the wallet from this phone and gives it a new PeerX ID. Money in your wallet is not lost: the 24 words bring it back.',
      confirm: 'Erase everything',
      destructive: true,
    );
    if (!yes || !mounted) return;
    setState(() => _erasing = true);
    await AppLock.instance.eraseEverything();
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final lock = AppLock.instance;
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: _erasing
            ? const Center(child: CupertinoActivityIndicator())
            : Column(
                children: [
                  const SizedBox(height: Space.xxl),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset('assets/icons/icon.png', width: 64, height: 64, fit: BoxFit.cover),
                  ),
                  Expanded(
                    child: PinPad(
                      key: _pad,
                      title: 'Enter PIN',
                      onComplete: _check,
                      onBiometric: _bioOn ? _biometric : null,
                      biometricIcon: _bioName.contains('Face') ? CupertinoIcons.person_crop_circle : CupertinoIcons.hand_point_right,
                    ),
                  ),
                  if (lock.wantsUnlock)
                    CupertinoButton(
                      onPressed: AppLock.instance.cancelUnlockRequest,
                      child: Text('Back to call', style: PxType.body.copyWith(color: c.accent)),
                    ),
                  CupertinoButton(
                    onPressed: _forgot,
                    child: Text('Forgot PIN?', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
                  ),
                  const SizedBox(height: Space.s),
                ],
              ),
      ),
    );
  }
}

/// Hides the app in the app switcher.
class LockCover extends StatelessWidget {
  const LockCover({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ColoredBox(
      color: c.background,
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Image.asset('assets/icons/icon.png', width: 88, height: 88, fit: BoxFit.cover),
        ),
      ),
    );
  }
}
