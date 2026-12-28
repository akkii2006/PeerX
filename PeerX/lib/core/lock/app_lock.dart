import '../wallet/wallet_auth.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/db/database.dart';
import '../calls/call_service.dart';
import '../identity/identity_service.dart';
import '../identity/shared_push_store.dart';
import '../settings/settings_service.dart';
import '../wallet/wallet_keys.dart';

/// What happened when a PIN was tried.
enum PinResult { ok, wrong, waiting }

/// Locks the app behind a 6-digit PIN, with fingerprint or face as a quick
/// way in. The PIN is only ever stored as a salted hash in the phone's secure
/// storage. There is no account, so there is no way to get a forgotten PIN
/// back: the only way out is to erase PeerX and start again.
class AppLock extends ChangeNotifier with WidgetsBindingObserver {
  AppLock._();
  static final AppLock instance = AppLock._();

  static const pinLength = 6;
  static const afterChoices = [0, 30, 60, 300]; // seconds in the background

  static const _kOn = 'app_lock_on';
  static const _kBio = 'app_lock_bio';
  static const _kAfter = 'app_lock_after';
  static const _storage = FlutterSecureStorage(aOptions: pxAndroidSecure);
  static const _kHash = 'applock_hash';
  static const _kSalt = 'applock_salt';
  static const _kFails = 'applock_fails';
  static const _kUntil = 'applock_until';
  static const _screen = MethodChannel('peerx/call');
  static final _kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 20000, bits: 256);

  bool _started = false;
  bool _locked = false;
  bool _cover = false;
  DateTime? _leftAt;
  Completer<bool>? _unlockAsk;

  bool get enabled => SettingsService().rawString(_kOn) == '1';
  bool get biometrics => SettingsService().rawString(_kBio) == '1';
  int get lockAfter => int.tryParse(SettingsService().rawString(_kAfter) ?? '') ?? 30;

  /// The lock screen is up.
  bool get locked => enabled && _locked;

  /// The app switcher must not show what is inside.
  bool get cover => enabled && _cover;

  /// A call asked for the PIN so someone can leave the call screen.
  bool get wantsUnlock => _unlockAsk != null;

  /// Call once the settings are loaded.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    if (enabled) _locked = true;
    _applyScreenFlag();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!enabled) return;
    switch (state) {
      case AppLifecycleState.inactive:
        _setCover(true);
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _leftAt ??= DateTime.now();
        _setCover(true);
      case AppLifecycleState.resumed:
        _setCover(false);
        final left = _leftAt;
        _leftAt = null;
        // A call keeps the app open however long it takes.
        if (left != null && !CallService().inCall && DateTime.now().difference(left).inSeconds >= lockAfter) {
          lockNow();
        }
      default:
        break;
    }
  }

  void _setCover(bool v) {
    if (_cover == v) return;
    _cover = v;
    notifyListeners();
  }

  void lockNow() {
    if (!enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  /// Android: the recent-apps picture and screenshots stay blank while the
  /// lock is on.
  void _applyScreenFlag() {
    if (!Platform.isAndroid) return;
    _screen.invokeMethod('secure', enabled).catchError((_) {});
  }

  /// For screens that switch the secure flag themselves (the recovery phrase):
  /// it stays on while the lock is on.
  final _secureKeys = <String>{};

  /// Keeps screenshots and screen recordings from showing the app while
  /// [on]. Several screens can ask at once ([key]); it stays blocked until
  /// all have let go. Android blocks the capture itself. On iPhone the screen
  /// is made to appear black in captures.
  void secureScreen(bool on, {String key = 'screen'}) {
    on ? _secureKeys.add(key) : _secureKeys.remove(key);
    final want = _secureKeys.isNotEmpty;
    if (Platform.isAndroid) {
      _screen.invokeMethod('secure', want || enabled).catchError((_) {});
    } else if (Platform.isIOS) {
      _screen.invokeMethod('secure', want).catchError((_) {});
    }
  }

  // ── The PIN ───────────────────────────────────────────────────────────────

  Future<String> _hash(String pin, List<int> salt) async {
    final key = await _kdf.deriveKeyFromPassword(password: pin, nonce: salt);
    return base64Encode(await key.extractBytes());
  }

  /// How long a person must wait before trying again, or null.
  Future<Duration?> waitLeft() async {
    final until = int.tryParse(await _storage.read(key: _kUntil) ?? '') ?? 0;
    final left = until - DateTime.now().millisecondsSinceEpoch;
    return left > 0 ? Duration(milliseconds: left) : null;
  }

  Future<PinResult> tryPin(String pin) async {
    if (await waitLeft() != null) return PinResult.waiting;
    final saltB64 = await _storage.read(key: _kSalt);
    final want = await _storage.read(key: _kHash);
    if (saltB64 == null || want == null) return PinResult.ok; // nothing set: never lock anyone out
    final got = await _hash(pin, base64Decode(saltB64));
    if (got == want) {
      await _storage.write(key: _kFails, value: '0');
      return PinResult.ok;
    }
    final fails = (int.tryParse(await _storage.read(key: _kFails) ?? '') ?? 0) + 1;
    await _storage.write(key: _kFails, value: '$fails');
    // After 5 wrong tries: 30 seconds, then double each time, up to an hour.
    if (fails >= 5) {
      final secs = min(3600, 30 * pow(2, fails - 5).toInt());
      await _storage.write(key: _kUntil, value: '${DateTime.now().add(Duration(seconds: secs)).millisecondsSinceEpoch}');
    }
    return PinResult.wrong;
  }

  Future<void> _storePin(String pin) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    await _storage.write(key: _kSalt, value: base64Encode(salt));
    await _storage.write(key: _kHash, value: await _hash(pin, salt));
    await _storage.write(key: _kFails, value: '0');
    await _storage.delete(key: _kUntil);
  }

  Future<void> enable(String pin) async {
    await _storePin(pin);
    final s = SettingsService();
    await s.putString(_kOn, '1');
    if (await biometricsAvailable() && s.rawString(_kBio) == null) await s.putString(_kBio, '1');
    if (s.rawString(_kAfter) == null) await s.putString(_kAfter, '30');
    _locked = false;
    _applyScreenFlag();
    unawaited(SharedPushStore.sync());
    notifyListeners();
  }

  Future<void> changePin(String pin) => _storePin(pin);

  Future<void> disable() async {
    await SettingsService().putString(_kOn, '0');
    for (final k in [_kHash, _kSalt, _kFails, _kUntil]) {
      await _storage.delete(key: k);
    }
    _locked = false;
    _applyScreenFlag();
    unawaited(SharedPushStore.sync());
    notifyListeners();
  }

  Future<void> setBiometrics(bool on) async {
    await SettingsService().putString(_kBio, on ? '1' : '0');
    notifyListeners();
  }

  Future<void> setLockAfter(int seconds) async {
    await SettingsService().putString(_kAfter, '$seconds');
    notifyListeners();
  }

  // ── Fingerprint or face ───────────────────────────────────────────────────

  final _bio = LocalAuthentication();

  Future<bool> biometricsAvailable() async {
    try {
      return await _bio.canCheckBiometrics && (await _bio.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// "Face ID", "Touch ID" or "Fingerprint", for the settings text.
  Future<String> biometricName() async {
    try {
      final list = await _bio.getAvailableBiometrics();
      if (list.contains(BiometricType.face)) return Platform.isIOS ? 'Face ID' : 'Face unlock';
      return Platform.isIOS ? 'Touch ID' : 'Fingerprint';
    } catch (_) {
      return 'Fingerprint';
    }
  }

  Future<bool> askBiometrics(String reason) async {
    try {
      return await _bio.authenticate(localizedReason: reason, biometricOnly: true, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    }
  }

  // ── Unlocking ─────────────────────────────────────────────────────────────

  void unlocked() {
    _locked = false;
    final ask = _unlockAsk;
    _unlockAsk = null;
    if (ask != null && !ask.isCompleted) ask.complete(true);
    notifyListeners();
  }

  /// During a call: the call screen is open over the lock. Leaving it asks for
  /// the PIN first. True if the person unlocked.
  Future<bool> requestUnlock() {
    if (!locked) return Future.value(true);
    final ask = _unlockAsk ??= Completer<bool>();
    notifyListeners();
    return ask.future;
  }

  /// "Back to call" on the lock screen.
  void cancelUnlockRequest() {
    final ask = _unlockAsk;
    _unlockAsk = null;
    if (ask != null && !ask.isCompleted) ask.complete(false);
    notifyListeners();
  }

  // ── Forgot the PIN ────────────────────────────────────────────────────────

  /// Erases everything PeerX keeps on this phone and gives it a new identity.
  /// The caller closes the app afterwards.
  Future<void> eraseEverything() async {
    try {
      for (final t in database.allTables) {
        await database.delete(t).go();
      }
    } catch (_) {}
    try {
      await WalletKeys.instance.wipe();
    } catch (_) {}
    try {
      final docs = await getApplicationDocumentsDirectory();
      for (final name in ['attachments', 'avatars', 'wallpapers', 'split', 'library', 'peerz']) {
        final d = Directory('${docs.path}/$name');
        if (await d.exists()) await d.delete(recursive: true);
      }
    } catch (_) {}
    try {
      await IdentityService().regenerate();
    } catch (_) {}
    try {
      await _storage.deleteAll();
    } catch (_) {}
    try {
      final p = await SharedPreferences.getInstance();
      await p.clear();
    } catch (_) {}
  }
}


/// Face ID (or the phone's code) for one part of the app (Authenticator,
/// Passwords, a locked note), only when App Lock is off: with it on, the
/// whole app is already behind it.
Future<bool> confirmUnlessLocked(String reason) async {
  if (AppLock.instance.enabled) return true;
  return WalletAuth.confirm(reason);
}
