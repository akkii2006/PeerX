import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

/// Ring sounds made on the phone (no sound files shipped): a soft chime for an
/// incoming call and a quiet ringback while you wait for them to answer.
class Ringer {
  Ringer._();
  static final Ringer _instance = Ringer._();
  factory Ringer() => _instance;

  static const _rate = 22050;
  AudioPlayer? _player;
  final _files = <String, String>{};

  Future<void> incoming() => _play('ring_in', _chime);
  Future<void> ringback() => _play('ring_back', _ringback);

  Future<void> stop() async {
    final p = _player;
    _player = null;
    try { await p?.stop(); } catch (_) {}
    try { await p?.dispose(); } catch (_) {}
  }

  Future<void> _play(String name, Float64List Function() make) async {
    await stop();
    try {
      final path = _files[name] ??= await _write(name, make());
      final p = AudioPlayer(handleAudioSessionActivation: false);
      _player = p;
      await p.setFilePath(path);
      await p.setLoopMode(LoopMode.one);
      if (_player != p) return; // stopped while loading
      await p.play();
    } catch (_) {}
  }

  // Three rising notes with a bell-like fade, twice, then a pause.
  Float64List _chime() {
    final out = Float64List((_rate * 2.6).round());
    const notes = [659.25, 783.99, 1046.5]; // E5 G5 C6
    for (var rep = 0; rep < 2; rep++) {
      for (var n = 0; n < notes.length; n++) {
        final start = ((rep * 0.62 + n * 0.17) * _rate).round();
        final len = (0.55 * _rate).round();
        for (var i = 0; i < len && start + i < out.length; i++) {
          final t = i / _rate;
          final env = math.exp(-t * 7) * math.min(1, t * 200);
          final f = notes[n];
          out[start + i] += env * 0.32 *
              (math.sin(2 * math.pi * f * t) + 0.3 * math.sin(4 * math.pi * f * t));
        }
      }
    }
    return out;
  }

  // Two blended tones for 1.2 s, then 3 s of quiet.
  Float64List _ringback() {
    final out = Float64List((_rate * 4.2).round());
    final on = (_rate * 1.2).round();
    for (var i = 0; i < on; i++) {
      final t = i / _rate;
      final env = math.min(1, math.min(t, 1.2 - t) * 40);
      out[i] = env * 0.12 * (math.sin(2 * math.pi * 440 * t) + math.sin(2 * math.pi * 480 * t));
    }
    return out;
  }

  Future<String> _write(String name, Float64List samples) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name.wav');
    final data = ByteData(44 + samples.length * 2);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) data.setUint8(o + i, s.codeUnitAt(i));
    }
    str(0, 'RIFF');
    data.setUint32(4, 36 + samples.length * 2, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, _rate, Endian.little);
    data.setUint32(28, _rate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    str(36, 'data');
    data.setUint32(40, samples.length * 2, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
      data.setInt16(44 + i * 2, v, Endian.little);
    }
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return file.path;
  }
}
