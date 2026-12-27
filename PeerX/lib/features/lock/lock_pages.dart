import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/lock/app_lock.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import 'pin_pad.dart';

/// Settings > Privacy > App lock.
class AppLockPage extends StatefulWidget {
  const AppLockPage({super.key});

  @override
  State<AppLockPage> createState() => _AppLockPageState();
}

class _AppLockPageState extends State<AppLockPage> {
  bool _bioAvailable = false;
  String _bioName = 'Fingerprint';

  @override
  void initState() {
    super.initState();
    () async {
      final a = await AppLock.instance.biometricsAvailable();
      final n = await AppLock.instance.biometricName();
      if (mounted) setState(() {
        _bioAvailable = a;
        _bioName = n;
      });
    }();
  }

  static String _afterLabel(int s) => switch (s) {
        0 => 'Immediately',
        30 => 'After 30 seconds',
        60 => 'After 1 minute',
        300 => 'After 5 minutes',
        _ => 'After $s seconds',
      };

  Future<void> _toggle(bool on) async {
    final lock = AppLock.instance;
    if (on) {
      final ok = await pushPage<bool>(context, const PinSetupPage()) ?? false;
      if (ok && mounted) setState(() {});
    } else {
      if (!await verifyPin(context, title: 'Enter your PIN to turn the lock off')) return;
      await lock.disable();
      if (mounted) setState(() {});
    }
  }

  Future<void> _bio(bool on) async {
    final lock = AppLock.instance;
    if (on && !await lock.askBiometrics('Use $_bioName to unlock PeerX')) return;
    await lock.setBiometrics(on);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppLock.instance,
      builder: (context, _) {
        final lock = AppLock.instance;
        final on = lock.enabled;
        return PxListPage(title: 'App lock', children: [
          PxSection(
            footer: 'A forgotten PIN can not be recovered.',
            children: [
              PxSwitchRow(
                leading: PxRowIcon(CupertinoIcons.lock_shield_fill, const Color(0xFF3D7BFF)),
                title: 'Use app lock',
                value: on,
                onChanged: _toggle,
              ),
            ],
          ),
          if (on)
            PxSection(children: [
              if (_bioAvailable)
                PxSwitchRow(
                  leading: PxRowIcon(CupertinoIcons.person_crop_circle_badge_checkmark, const Color(0xFF34C759)),
                  title: 'Unlock with $_bioName',
                  value: lock.biometrics,
                  onChanged: _bio,
                ),
              PxRow(
                leading: PxRowIcon(CupertinoIcons.timer, const Color(0xFFFF9F0A)),
                title: 'Lock',
                value: _afterLabel(lock.lockAfter),
                chevron: true,
                onTap: () => showActions(context, title: 'Lock', actions: [
                  for (final s in AppLock.afterChoices) PxAction(_afterLabel(s), () => lock.setLockAfter(s)),
                ]),
              ),
              PxRow(
                leading: PxRowIcon(CupertinoIcons.number, const Color(0xFF8E8E93)),
                title: 'Change PIN',
                chevron: true,
                onTap: () async {
                  if (!await verifyPin(context, title: 'Enter your current PIN')) return;
                  if (!context.mounted) return;
                  final ok = await pushPage<bool>(context, const PinSetupPage(changing: true)) ?? false;
                  if (ok && context.mounted) showToast(context, 'PIN changed', icon: CupertinoIcons.checkmark_alt);
                },
              ),
            ]),
        ]);
      },
    );
  }
}

/// Choose a PIN twice.
class PinSetupPage extends StatefulWidget {
  final bool changing;
  const PinSetupPage({super.key, this.changing = false});

  @override
  State<PinSetupPage> createState() => _PinSetupPageState();
}

class _PinSetupPageState extends State<PinSetupPage> {
  String? _first;
  Key _padKey = UniqueKey();

  Future<String?> _done(String pin) async {
    if (_first == null) {
      setState(() {
        _first = pin;
        _padKey = UniqueKey();
      });
      return null;
    }
    if (pin != _first) {
      setState(() {
        _first = null;
        _padKey = UniqueKey();
      });
      return 'The PINs did not match. Start again.';
    }
    if (widget.changing) {
      await AppLock.instance.changePin(pin);
    } else {
      await AppLock.instance.enable(pin);
    }
    Haptics.success();
    if (mounted) Navigator.of(context).pop(true);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.background,
      appBar: const PxTopBar(),
      body: SafeArea(
        child: PinPad(
          key: _padKey,
          title: _first == null ? 'Choose a PIN' : 'Confirm your PIN',
          message: _first == null ? '${AppLock.pinLength} digits. There is no way to recover it.' : null,
          onComplete: _done,
        ),
      ),
    );
  }
}

/// Asks for the current PIN. True if it was right.
Future<bool> verifyPin(BuildContext context, {required String title}) async {
  final ok = await Navigator.of(context).push<bool>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => _VerifyPinPage(title: title)));
  return ok ?? false;
}

class _VerifyPinPage extends StatelessWidget {
  final String title;
  const _VerifyPinPage({required this.title});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.background,
      appBar: const PxTopBar(),
      body: SafeArea(
        child: PinPad(
          title: title,
          onComplete: (pin) async {
            switch (await AppLock.instance.tryPin(pin)) {
              case PinResult.ok:
                if (context.mounted) Navigator.of(context).pop(true);
                return null;
              case PinResult.waiting:
                return 'Too many tries. Wait a moment.';
              case PinResult.wrong:
                return 'Wrong PIN';
            }
          },
        ),
      ),
    );
  }
}
