import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_compress/video_compress.dart';
import 'peery_codec.dart';
import 'package:peerx/core/worker/bg.dart';

/// Files bigger than this get a "that's a little too big" note. Nothing is
/// ever refused.
const peeryComfortBytes = 5 * 1024 * 1024;

/// How fast codes can realistically be read: bytes of file per second, for
/// each of the three speeds.
const peerySpeeds = <({String name, int block, int fps, String note})>[
  (name: 'Careful', block: 450, fps: 6, note: 'Smaller, easier codes. For older cameras or a shaky hand.'),
  (name: 'Normal', block: 700, fps: 9, note: 'Works on most phones.'),
  (name: 'Fast', block: 1000, fps: 12, note: 'Denser codes. Needs a good camera and a steady hold.'),
];

/// Bytes of file carried per second at a speed.
double peeryRate(int speed, {int? fps}) => peerySpeeds[speed].block * (fps ?? peerySpeeds[speed].fps) / 1.12;

/// "about 4 min", "about 2 h 10 min".
String peeryTime(double seconds) {
  final s = seconds.isFinite ? seconds.round() : 0;
  if (s < 45) return 'under a minute';
  final m = (s / 60).round();
  if (m < 60) return 'about $m min';
  final h = m ~/ 60, r = m % 60;
  if (h >= 24) return 'over a day';
  return r < 5 ? 'about $h h' : 'about $h h $r min';
}

String peerySize(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(b < 10240 ? 1 : 0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1048576).toStringAsFixed(b < 10485760 ? 1 : 0)} MB';
  return '${(b / 1073741824).toStringAsFixed(1)} GB';
}

// ── What is being sent ───────────────────────────────────────────────────────

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

const _photoExts = {'jpg', 'jpeg', 'png', 'heic', 'heif', 'webp'};
const _videoExts = {'mp4', 'mov', 'm4v', '3gp', 'mkv', 'avi', 'webm'};
const _packedExts = {'zip', 'gz', 'tgz', '7z', 'rar', 'bz2', 'xz', 'jpg', 'jpeg', 'png', 'heic', 'heif', 'webp', 'gif', 'mp4', 'mov', 'm4v', 'mp3', 'aac', 'm4a', 'mkv', 'webm', 'pdf', 'docx', 'xlsx', 'pptx', 'apk', 'ipa'};

class PeerYItem {
  final String path, name;
  final int size;
  PeerYItem(this.path, this.name, this.size);

  bool get isPhoto => _photoExts.contains(_ext(name));
  bool get isVideo => _videoExts.contains(_ext(name));
  bool get isArchive => const {'zip', 'gz', 'tgz', '7z', 'rar', 'bz2', 'xz'}.contains(_ext(name));
}

/// How hard to squeeze photos and videos before sending.
class PeerYSqueeze {
  int photo; // 100 leaves photos as they are; lower is smaller
  int video; // 0 as they are, then 1080p, 720p, 540p, 480p
  bool gzip; // pack other files smaller when that helps
  PeerYSqueeze({this.photo = 70, this.video = 2, this.gzip = true});

  static const videoNames = ['Original', '1080p', '720p', '540p', '480p'];
  static const videoCut = [1.0, 0.55, 0.3, 0.18, 0.12]; // about how much is left
  static const videoQuality = [VideoQuality.DefaultQuality, VideoQuality.Res1920x1080Quality, VideoQuality.Res1280x720Quality, VideoQuality.Res960x540Quality, VideoQuality.Res640x480Quality];

  /// The longest side a photo is cut to, and its JPEG quality.
  int get photoSide => (900 + (photo - 20) / 75 * 3200).round().clamp(900, 4100);
}

/// A package ready to show as codes.
class PeerYPackage {
  final PeerYHeader header;
  final File file;
  final Uint8List? key;
  final Directory work; // temporary files, to remove when done
  final int originalSize;
  PeerYPackage(this.header, this.file, this.key, this.work, this.originalSize);

  Future<void> dispose() async {
    try {
      await work.delete(recursive: true);
    } catch (_) {}
  }
}

typedef PeerYProgress = void Function(String stage, double fraction);

/// Squeezes, bundles, packs and signs what was picked.
Future<PeerYPackage> peeryPrepare(List<PeerYItem> items, PeerYSqueeze sq, {required int block, String passcode = '', PeerYProgress? onProgress}) async {
  final tmp = await getTemporaryDirectory();
  final work = await Directory('${tmp.path}/peery_${DateTime.now().millisecondsSinceEpoch}').create(recursive: true);
  try {
    final done = <({String name, File file})>[];
    final original = items.fold<int>(0, (a, i) => a + i.size);
    for (var k = 0; k < items.length; k++) {
      final it = items[k];
      final tag = items.length > 1 ? 'Item ${k + 1} of ${items.length}' : 'Preparing';
      void part(String s, double v) => onProgress?.call('$tag: $s', (k + v) / items.length);
      File f = File(it.path);
      var name = it.name;
      if (it.isPhoto && sq.photo < 100) {
        part('shrinking photo', 0.1);
        final out = await FlutterImageCompress.compressWithFile(it.path, minWidth: sq.photoSide, minHeight: sq.photoSide, quality: sq.photo, format: CompressFormat.jpeg, keepExif: false);
        if (out != null && out.length < it.size) {
          final dot = name.lastIndexOf('.');
          name = '${dot > 0 ? name.substring(0, dot) : name}.jpg';
          f = await File('${work.path}/p$k.jpg').writeAsBytes(out);
        }
      } else if (it.isVideo && sq.video > 0) {
        final sub = VideoCompress.compressProgress$.subscribe((p) => part('shrinking video', (p / 100).clamp(0.0, 1.0)));
        try {
          final info = await VideoCompress.compressVideo(it.path, quality: PeerYSqueeze.videoQuality[sq.video], includeAudio: true, deleteOrigin: false);
          final cf = info?.file;
          if (cf != null && await cf.length() < it.size) {
            final dot = name.lastIndexOf('.');
            name = '${dot > 0 ? name.substring(0, dot) : name}.mp4';
            f = cf;
          }
        } finally {
          sub.unsubscribe();
        }
      }
      done.add((name: name, file: f));
    }
    onProgress?.call('Packing', 0.96);
    // One file goes as it is; several are put into one bundle.
    File pkg;
    var flags = 0;
    var kind = 4;
    String name;
    if (done.length == 1) {
      pkg = done.first.file;
      name = done.first.name;
      final src = items.first;
      kind = src.isPhoto ? 1 : (src.isVideo ? 2 : (src.isArchive ? 3 : 0));
    } else {
      pkg = File('${work.path}/bundle.pyb');
      await peeryWriteBundle(done, pkg);
      flags |= peeryBundle;
      name = '${done.length} files';
    }
    // Pack text, documents and the like smaller. Photos, videos and archives
    // are packed already, so they are left alone.
    final packable = done.length > 1 ? done.any((d) => !_packedExts.contains(_ext(d.name))) : !_packedExts.contains(_ext(done.first.name));
    if (sq.gzip && packable && await pkg.length() > 2048) {
      final z = File('${work.path}/packed.gz');
      await pkg.openRead().transform(gzip.encoder).pipe(z.openWrite());
      if (await z.length() < (await pkg.length()) * 0.92) {
        pkg = z;
        flags |= peeryGzip;
      } else {
        await z.delete();
      }
    }
    final length = await pkg.length();
    if (length < 1) throw const FormatException('That file is empty');
    final sha = Uint8List.fromList((await sha256.bind(pkg.openRead()).first).bytes);
    Uint8List? salt, check, key;
    if (passcode.isNotEmpty) {
      onProgress?.call('Locking with the passcode', 0.98);
      salt = Uint8List.fromList(List.generate(8, (_) => math.Random.secure().nextInt(256)));
      final s = salt;
      final k = await bg(() => peeryKey(passcode, s));
      key = k;
      check = peeryCheck(k);
      flags |= peeryEncrypted;
    }
    final session = math.Random.secure().nextInt(0x7FFFFFFF) + 1;
    final header = PeerYHeader(session: session, flags: flags, kind: kind, block: block, length: length, sha: sha, name: name, salt: salt, check: check);
    onProgress?.call('Ready', 1);
    return PeerYPackage(header, pkg, key, work, original);
  } catch (_) {
    try {
      await work.delete(recursive: true);
    } catch (_) {}
    rethrow;
  }
}

// ── Receiving: from the finished stream to files ────────────────────────────

class PeerYDamaged implements Exception {
  final String message;
  const PeerYDamaged(this.message);
  @override
  String toString() => message;
}

/// Turns a fully received stream into the files that were sent: unlocks it,
/// checks it is exactly what the sender had, unpacks it. Files end up in a
/// folder of their own.
Future<List<File>> peeryFinish(PeerYDecoder dec, PeerYHeader h, {Uint8List? key}) async {
  dec.finish();
  final docs = await getApplicationDocumentsDirectory();
  final dir = await Directory('${docs.path}/peery_in/${h.session.toRadixString(16)}').create(recursive: true);
  var path = dec.path;
  final scratch = <String>[dec.path];
  try {
    if (h.encrypted) {
      final out = '${dir.path}/unlocked.part';
      final k = key!;
      await bg(() => peeryUnscramble(path, out, h, k));
      scratch.add(out);
      path = out;
    }
    final digest = await sha256.bind(File(path).openRead()).first;
    if (!_same(digest.bytes, h.sha)) {
      throw PeerYDamaged(h.encrypted ? 'Wrong passcode, or the file came through damaged' : 'The file came through damaged. Try again');
    }
    if (h.gzipped) {
      final out = '${dir.path}/unpacked.part';
      await File(path).openRead().transform(gzip.decoder).pipe(File(out).openWrite());
      scratch.add(out);
      path = out;
    }
    final List<File> files;
    if (h.bundle) {
      files = peeryReadBundle(File(path), dir);
    } else {
      var n = h.name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
      if (n.isEmpty || n.startsWith('.')) n = 'PeerY file';
      final target = File('${dir.path}/$n');
      files = [await File(path).copy(target.path)];
    }
    return [for (final f in files) await _fixExt(f)];
  } finally {
    for (final s in scratch) {
      try {
        await File(s).delete();
      } catch (_) {}
    }
  }
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

/// What a file really is, from its first bytes: an extension, or null.
String? peerySniff(List<int> b) {
  bool at(int o, List<int> sig) {
    if (b.length < o + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[o + i] != sig[i]) return false;
    }
    return true;
  }
  List<int> a(String s) => s.codeUnits;
  if (at(0, [0xFF, 0xD8, 0xFF])) return 'jpg';
  if (at(0, [0x89, 0x50, 0x4E, 0x47])) return 'png';
  if (at(0, a('GIF8'))) return 'gif';
  if (at(0, a('RIFF')) && at(8, a('WEBP'))) return 'webp';
  if (at(0, a('%PDF'))) return 'pdf';
  if (at(0, [0x50, 0x4B, 0x03, 0x04])) return 'zip';
  if (at(4, a('ftyp'))) {
    final brand = b.length >= 12 ? String.fromCharCodes(b.sublist(8, 12)) : '';
    if (const {'heic', 'heix', 'mif1', 'msf1', 'hevc', 'heim', 'heis'}.contains(brand)) return 'heic';
    if (brand == 'qt  ') return 'mov';
    return 'mp4';
  }
  return null;
}

const _knownExts = {..._photoExts, ..._videoExts, 'gif', 'pdf', 'zip', 'txt', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'csv', 'mp3', 'm4a', 'aac', 'wav', 'apk', 'json', 'rar', '7z', 'gz'};

/// Gives a file the right extension when its name lost it.
Future<File> _fixExt(File f) async {
  final name = f.path.split('/').last;
  if (_knownExts.contains(_ext(name))) return f;
  final raf = await f.open();
  final head = await raf.read(16);
  await raf.close();
  final e = peerySniff(head);
  if (e == null) return f;
  final dot = name.lastIndexOf('.');
  final base = dot > 0 && name.length - dot <= 6 ? name.substring(0, dot) : name;
  return f.rename('${f.parent.path}/$base.$e');
}

// ── Received files, kept until saved or thrown away ─────────────────────────

class PeerYInbox {
  final Directory dir;
  final List<File> files;
  final DateTime at;
  const PeerYInbox(this.dir, this.files, this.at);
}

Future<Directory> _inRoot() async {
  final docs = await getApplicationDocumentsDirectory();
  return Directory('${docs.path}/peery_in').create(recursive: true);
}

/// Received files not saved yet, newest first.
Future<List<PeerYInbox>> peeryUnsaved() async {
  final out = <PeerYInbox>[];
  try {
    final root = await _inRoot();
    await for (final e in root.list()) {
      if (e is! Directory || await File('${e.path}/.saved').exists()) continue;
      final files = <File>[];
      await for (final f in e.list()) {
        if (f is File && !f.path.split('/').last.startsWith('.') && !f.path.endsWith('.part')) files.add(f);
      }
      if (files.isEmpty) continue;
      out.add(PeerYInbox(e, files, (await e.stat()).modified));
    }
  } catch (_) {}
  out.sort((a, b) => b.at.compareTo(a.at));
  return out;
}

Future<void> peeryMarkSaved(Directory dir) async {
  try {
    await File('${dir.path}/.saved').writeAsString('1');
  } catch (_) {}
}

Future<void> peeryDiscard(Directory dir) async {
  try {
    await dir.delete(recursive: true);
  } catch (_) {}
}

/// Saved files go after a day, unsaved ones after a week, and half-received
/// leftovers after a day.
Future<void> peeryTidy() async {
  try {
    final root = await _inRoot();
    final now = DateTime.now();
    await for (final e in root.list()) {
      final age = now.difference((await e.stat()).modified);
      if (e is Directory) {
        final saved = await File('${e.path}/.saved').exists();
        if (age > (saved ? const Duration(days: 1) : const Duration(days: 7))) await e.delete(recursive: true);
      } else if (e is File && age > const Duration(days: 1)) {
        await e.delete();
      }
    }
  } catch (_) {}
}
