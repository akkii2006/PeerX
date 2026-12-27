import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:uuid/uuid.dart';
import 'package:video_compress/video_compress.dart';
import '../settings/app_prefs.dart';
import 'attachment.dart';

/// Thrown when something can't be sent at all. The message is shown as is.
class AttachmentRefused implements Exception {
  final String message;
  const AttachmentRefused(this.message);
  @override
  String toString() => message;
}

/// An attachment ready to send.
class PreparedAttachment {
  final String    kind;
  final String    name;
  final String    mime;
  final Uint8List data;      // the real file, kept on this phone
  final Uint8List wireData;  // what goes over the wire (maybe zipped)
  final bool      compressed;
  final int       durationMs; // voice messages

  const PreparedAttachment({
    required this.kind,
    required this.name,
    required this.mime,
    required this.data,
    required this.wireData,
    required this.compressed,
    this.durationMs = 0,
  });
}

/// Reports what is happening. [value] is 0..1.
typedef ProgressCallback = void Function(String label, double value);

/// Asks the user whether to send something that couldn't be made small
/// enough. Returns true to send.
typedef ConfirmLarge = Future<bool> Function(String message);

// Reading a whole file into memory to zip it is only sensible up to a point.
const _maxFileToRead = hardMaxBytes;
const _skipZipAbove  = 32 * 1024 * 1024;

const compressingLabel = 'Compressing';

/// Turns a picked file into something sendable:
///  - photos are always shrunk to 2 MB,
///  - everything else is zipped toward 10 MB.
/// If a file can't reach its target, it may still go up to 20 MB after a
/// warning. Past that it is refused.
Future<PreparedAttachment> prepareAttachment({
  required String           path,
  required String           name,
  required ProgressCallback onProgress,
  required ConfirmLarge     confirmLarge,
  bool                      original = false,
}) async {
  final cleanName = sanitizeFileName(name);
  final mime      = guessMime(cleanName);

  if (kindForMime(mime) == 'image') {
    // HD: the photo goes exactly as it is, byte for byte.
    if (original) return _asIs(path, cleanName, mime);
    try {
      return await _photo(path, cleanName, onProgress);
    } catch (_) {
      // Not an image we can re-encode (for example SVG): send it as a file.
    }
  }
  return _file(path, cleanName, mime, onProgress, confirmLarge);
}

String _withExtension(String name, String ext) {
  final dot  = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  return '$base.$ext';
}

Future<PreparedAttachment> _asIs(String path, String name, String mime) async {
  final file = File(path);
  final size = await file.length();
  if (size > photoMaxBytes) {
    throw AttachmentRefused('This photo is ${formatSize(size)}. The limit is ${formatSize(photoMaxBytes)}.');
  }
  final data = await file.readAsBytes();
  return PreparedAttachment(kind: 'image', name: name, mime: mime, data: data, wireData: data, compressed: false);
}

// ── Photos ───────────────────────────────────────────────────────────────────

Future<PreparedAttachment> _photo(String path, String name, ProgressCallback onProgress) async {
  onProgress(compressingLabel, 0);
  // "Original" sends the photo as it is, when it is a common format and not huge.
  if (AppPrefs.instance.photoQuality == 3) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    final f = File(path);
    if (const ['jpg', 'jpeg', 'png', 'webp'].contains(ext) && await f.length() <= 25 * 1024 * 1024) {
      final data = await f.readAsBytes();
      onProgress(compressingLabel, 1);
      return PreparedAttachment(kind: 'image', name: name, mime: guessMime(name), data: data, wireData: data, compressed: false);
    }
  }
  final data = await shrinkImage(path, onProgress: (v) => onProgress(compressingLabel, v));
  return PreparedAttachment(
    kind: 'image', name: _withExtension(name, 'jpg'), mime: 'image/jpeg',
    data: data, wireData: data, compressed: false,
  );
}

// ── Other files (including videos, which are not compressed) ─────────────────

Future<PreparedAttachment> _file(
  String path,
  String name,
  String mime,
  ProgressCallback onProgress,
  ConfirmLarge confirmLarge,
) async {
  onProgress(compressingLabel, 0);
  final file = File(path);
  final size = await file.length();
  if (size > _maxFileToRead) {
    throw AttachmentRefused(
        'This file is ${formatSize(size)}. The limit is ${formatSize(hardMaxBytes)}.');
  }

  final raw    = await file.readAsBytes();
  // Big files are almost always compressed already (video, archives), and
  // zipping 100 MB would take a while and a lot of memory for nothing.
  final packed = raw.length > _skipZipAbove
      ? (data: raw, compressed: false)
      : await tryGzip(raw, onProgress: (v) => onProgress(compressingLabel, v));
  final wireSize = packed.data.length;

  if (wireSize > fileTargetBytes) {
    if (wireSize > hardMaxBytes) {
      throw AttachmentRefused(
          'This file is ${formatSize(wireSize)} even after compressing. The limit is ${formatSize(hardMaxBytes)}.');
    }
    final ok = await confirmLarge(wireSize > bigFileBytes
        ? 'This is a big file (${formatSize(wireSize)}). It may take a while and use a lot of data. The other person needs to be online.'
        : 'This file couldn\'t be made smaller than ${formatSize(wireSize)}. '
            'It may take a while to send.');
    if (!ok) throw const AttachmentRefused('Cancelled');
  }

  return PreparedAttachment(
    kind: 'file', name: name, mime: mime,
    data: raw, wireData: packed.data, compressed: packed.compressed,
  );
}

// ── Videos ───────────────────────────────────────────────────────────────────

/// Shrinks a video on the phone, then sends it like any other file. If it is
/// still too big it is shrunk harder, and refused only if that is not enough.
Future<PreparedAttachment> prepareVideo({
  required String path,
  required String name,
  required ProgressCallback onProgress,
}) async {
  const label = 'Compressing video';
  final sub = VideoCompress.compressProgress$.subscribe((p) => onProgress(label, (p / 100).clamp(0.0, 1.0)));
  try {
    onProgress(label, 0);
    var info = await VideoCompress.compressVideo(path, quality: VideoQuality.MediumQuality, includeAudio: true, deleteOrigin: false);
    var file = info?.file;
    if (file == null) throw const AttachmentRefused('Could not read that video');
    var size = await file.length();
    if (size > hardMaxBytes) {
      info = await VideoCompress.compressVideo(path, quality: VideoQuality.LowQuality, includeAudio: true, deleteOrigin: false);
      file = info?.file ?? file;
      size = await file.length();
    }
    if (size > hardMaxBytes) {
      throw AttachmentRefused('This video is ${formatSize(size)} even after compressing. The limit is ${formatSize(hardMaxBytes)}. Try a shorter clip.');
    }
    final data = await file.readAsBytes();
    return PreparedAttachment(
      kind: 'video',
      name: _withExtension(sanitizeFileName(name), 'mp4'),
      mime: 'video/mp4',
      data: data,
      wireData: data,
      compressed: false,
      durationMs: (info?.duration ?? 0).round(),
    );
  } finally {
    sub.unsubscribe();
    unawaited(VideoCompress.deleteAllCache());
  }
}

/// The same photo or video, sent as view once: a new name starting with
/// "once_" (see disappearing.dart), so older versions still show it. Only
/// photos and videos can be view once.
PreparedAttachment toViewOnce(PreparedAttachment p) {
  if (p.kind != 'image' && p.kind != 'video') return p;
  final dot = p.name.lastIndexOf('.');
  final ext = dot < 0 ? (p.kind == 'video' ? 'mp4' : 'jpg') : p.name.substring(dot + 1);
  final id = const Uuid().v4().substring(0, 8);
  return PreparedAttachment(
    kind: p.kind, name: 'once_$id.$ext', mime: p.mime,
    data: p.data, wireData: p.wireData, compressed: p.compressed, durationMs: p.durationMs,
  );
}
