import 'package:local_auth/local_auth.dart';

/// Asks for Face ID, fingerprint or the phone passcode before money moves or
/// the recovery phrase is shown. A phone with no screen lock can't ask, so the
/// wallet works without the check and the app warns instead.
class WalletAuth {
  static final _auth = LocalAuthentication();

  /// Set once the phone has said it has no screen lock.
  static bool _noLock = false;

  static Future<bool> confirm(String reason) async {
    try {
      if (!await _auth.isDeviceSupported()) {
        _noLock = true;
        return true;
      }
      final ok = await _auth.authenticate(localizedReason: reason);
      if (ok) _noLock = false;
      return ok;
    } on LocalAuthException catch (e) {
      // No passcode, PIN or pattern set: nothing to check against. (Android
      // phones with a fingerprint sensor still say they support it.)
      if (e.code == LocalAuthExceptionCode.noCredentialsSet ||
          e.code == LocalAuthExceptionCode.noBiometricHardware) {
        _noLock = true;
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// False if the phone has no screen lock, so the app can warn.
  static Future<bool> phoneIsLocked() async {
    if (_noLock) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }
}
