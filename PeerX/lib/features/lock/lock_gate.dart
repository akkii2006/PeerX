import 'package:flutter/widgets.dart';
import '../../core/calls/call_service.dart';
import '../../core/lock/app_lock.dart';
import 'lock_screen.dart';

/// Puts the lock screen over the whole app while it is locked, and hides the
/// app in the app switcher. A call that is on screen stays visible: it is
/// the only thing reachable until the PIN is entered.
class AppLockGate extends StatelessWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppLock.instance, CallService()]),
      builder: (context, _) {
        final lock = AppLock.instance;
        final call = CallService();
        final callVisible = call.inCall && call.screenOpen && !lock.wantsUnlock;
        final show = lock.locked && !callVisible;
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (lock.cover && !show) const LockCover(),
            if (show) const LockScreen(),
          ],
        );
      },
    );
  }
}
