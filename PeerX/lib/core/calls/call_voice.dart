import 'package:just_audio/just_audio.dart';
import '../settings/app_prefs.dart';

/// Short spoken lines for the caller: why a call ended, or that it is trying
/// again. Male or female (Appearance > Extra > Call voice).
enum CallPrompt { retry, failed, declined, noanswer, busy }

class CallVoice {
  CallVoice._();
  static AudioPlayer? _p;

  /// Off in tests.
  static bool enabled = true;

  static String asset(CallPrompt p, {int? voice}) =>
      'assets/voice/${(voice ?? AppPrefs.instance.i('callVoice')) == 1 ? 'f' : 'm'}_${p.name}.m4a';

  /// Plays [p] once; returns when it has finished (or failed).
  static Future<void> say(CallPrompt p) async {
    if (!enabled) return;
    await stop();
    final player = AudioPlayer(handleAudioSessionActivation: false);
    _p = player;
    try {
      await player.setAsset(asset(p));
      await player.play();
      await player.processingStateStream.firstWhere((s) => s == ProcessingState.completed).timeout(const Duration(seconds: 6));
    } catch (_) {
    } finally {
      if (_p == player) _p = null;
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  static Future<void> stop() async {
    final p = _p;
    _p = null;
    try {
      await p?.stop();
      await p?.dispose();
    } catch (_) {}
  }
}
