import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Records a voice message: small AAC audio, a minute is about 240 KB.
class VoiceRecorder {
  final _recorder = AudioRecorder();
  DateTime? _startedAt;
  String? _path;

  /// Longest message, after which recording stops by itself.
  static const maxDuration = Duration(minutes: 5);

  bool get recording => _startedAt != null;

  Duration get elapsed =>
      _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  /// Starts recording. Returns false if the microphone isn't allowed.
  Future<bool> start() async {
    if (!await _recorder.hasPermission()) return false;
    final dir = await getTemporaryDirectory();
    _path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        encoder:     AudioEncoder.aacLc,
        bitRate:     32000,
        sampleRate:  22050,
        numChannels: 1,
      ),
      path: _path!,
    );
    _startedAt = DateTime.now();
    return true;
  }

  /// Stops and returns the recording, or null if there isn't one.
  Future<({String path, int durationMs})?> stop() async {
    if (_startedAt == null) return null;
    final ms = elapsed.inMilliseconds;
    final path = await _recorder.stop();
    _startedAt = null;
    if (path == null) return null;
    return (path: path, durationMs: ms);
  }

  /// Stops and throws the recording away.
  Future<void> cancel() async {
    if (_startedAt == null) return;
    _startedAt = null;
    try {
      await _recorder.cancel();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await cancel();
    await _recorder.dispose();
  }
}
