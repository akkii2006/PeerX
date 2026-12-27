import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../settings/app_prefs.dart';
import 'package:peerx/core/worker/bg.dart';

/// Everything is compressed before sending, to a target by type:
const photoTargetBytes = 2 * 1024 * 1024;  // photos are always shrunk to this
const fileTargetBytes  = 10 * 1024 * 1024; // other files are zipped down to this

/// If something can't be made smaller than its target, it may still be sent
/// (after a warning) up to this size. Beyond it, it is refused.
const hardMaxBytes = 500 * 1024 * 1024;
/// Photos stay at 100 MB.
const photoMaxBytes = 100 * 1024 * 1024;
/// Above this a file asks before sending.
const bigFileBytes = 100 * 1024 * 1024;

/// Local chat rows for attachments keep a reference here instead of text:
/// `\u0002att:` followed by JSON. Control characters can't be typed into the
/// chat box, so this can't be confused with a real message.
const attachmentPrefix = '\u0002att:';

class AttachmentInfo {
  final String kind; // image | audio | video | file
  final String name;
  final String mime;
  final int    size;
  final String path; // on this device

  /// Length of a voice message, in milliseconds.
  final int    durationMs;

  /// Photos sent together share one album ID; empty for a single photo.
  final String album;

  /// A voice message's words, once turned into text on this phone. Kept with
  /// the message only, so it goes when the message does.
  final String transcript;

  const AttachmentInfo({
    required this.kind,
    required this.name,
    required this.mime,
    required this.size,
    required this.path,
    this.durationMs = 0,
    this.album = '',
    this.transcript = '',
  });

  AttachmentInfo withTranscript(String t) =>
      AttachmentInfo(kind: kind, name: name, mime: mime, size: size, path: path, durationMs: durationMs, album: album, transcript: t);

  /// True while a file is still arriving: the reference exists, the file
  /// doesn't yet.
  bool get pending => path.isEmpty;

  /// Where attachments live on this phone. Set at startup. iOS can move an
  /// app's storage folder when it is updated or reinstalled, so the database
  /// keeps only each file's name and the folder is worked out when it's used.
  static String? folder;

  static String _fileNameOf(String stored) => stored.split(RegExp(r'[\\/]')).last;

  static String _resolve(String stored) {
    if (stored.isEmpty || folder == null) return stored;
    return '$folder/${_fileNameOf(stored)}'; // also repairs older full paths
  }

  String toRef() => attachmentPrefix +
      jsonEncode({
        'k': kind, 'n': name, 'm': mime, 's': size,
        'p': path.isEmpty ? '' : _fileNameOf(path),
        if (durationMs > 0) 'd': durationMs,
        if (album.isNotEmpty) 'g': album,
        if (transcript.isNotEmpty) 'x': transcript,
      });

  static AttachmentInfo? fromRef(String? plaintext) {
    if (plaintext == null || !plaintext.startsWith(attachmentPrefix)) return null;
    try {
      final j = jsonDecode(plaintext.substring(attachmentPrefix.length)) as Map<String, dynamic>;
      return AttachmentInfo(
        kind: j['k'] as String,
        name: j['n'] as String,
        mime: j['m'] as String,
        size: (j['s'] as num).toInt(),
        path: _resolve(j['p'] as String),
        durationMs: (j['d'] as num?)?.toInt() ?? 0,
        album: (j['g'] as String?) ?? '',
        transcript: (j['x'] as String?) ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Short text for chat previews and notifications.
  String get label => switch (kind) {
        'image' => 'Photo',
        'video' => 'Video',
        'audio' => name.startsWith('voicemail_') ? 'Voicemail' : 'Voice message',
        _       => name,
      };
}

/// Text for the chat list and notifications: attachments by type, text as is.
String previewText(String? plaintext) =>
    AttachmentInfo.fromRef(plaintext)?.label ?? (plaintext ?? '');

String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// ── Wire format ──────────────────────────────────────────────────────────────
// Sent as the plaintext of a normal encrypted message, so the relay sees
// nothing but a bigger message:
//   magic(4) | headerLength(4, big endian) | header JSON | file bytes

const _magic = [0x00, 0x50, 0x58, 0x41]; // NUL P X A: never starts a text message

/// [compressed] means [data] is gzip-compressed and must be unpacked;
/// [originalSize] is the size after unpacking.
Uint8List frameAttachment({
  required String kind,
  required String name,
  required String mime,
  required Uint8List data,
  bool compressed = false,
  int? originalSize,
  int durationMs = 0,
  String? album,
}) {
  final header = utf8.encode(jsonEncode({
    'k': kind,
    'n': name,
    'm': mime,
    's': originalSize ?? data.length,
    if (compressed) 'z': 1,
    if (durationMs > 0) 'd': durationMs,
    if (album != null && album.isNotEmpty) 'g': album,
  }));
  final out = BytesBuilder(copy: false)
    ..add(_magic)
    ..add(Uint8List(4)..buffer.asByteData().setUint32(0, header.length))
    ..add(header)
    ..add(data);
  return out.takeBytes();
}

class ParsedAttachment {
  final String kind;
  final String name;
  final String mime;
  final Uint8List data;
  final bool compressed;
  final int durationMs;
  final String album;
  ParsedAttachment(this.kind, this.name, this.mime, this.data,
      {this.compressed = false, this.durationMs = 0, this.album = ''});
}

/// The file's real bytes, unpacking them if they were sent compressed.
Future<Uint8List> attachmentBytes(ParsedAttachment a) async {
  if (!a.compressed) return a.data;
  final packed = a.data;
  return bg(() => safeGunzip(packed, hardMaxBytes));
}

/// Unzips [data], giving up if the result would pass [maxOut]. This stops a
/// tiny file that expands to gigabytes from taking the phone down.
Uint8List safeGunzip(Uint8List data, int maxOut) {
  final out  = BytesBuilder(copy: false);
  final sink = _LimitedSink(out, maxOut);
  final conv = gzip.decoder.startChunkedConversion(sink);
  const slice = 64 * 1024;
  for (var i = 0; i < data.length; i += slice) {
    conv.add(Uint8List.sublistView(data, i, i + slice > data.length ? data.length : i + slice));
  }
  conv.close();
  return out.takeBytes();
}

class _LimitedSink implements Sink<List<int>> {
  final BytesBuilder _out;
  final int          _max;
  _LimitedSink(this._out, this._max);

  @override
  void add(List<int> chunk) {
    _out.add(chunk);
    if (_out.length > _max) throw const FormatException('attachment too large');
  }

  @override
  void close() {}
}

/// Zips [data] and returns the smaller of the two, with a flag saying which.
/// [onProgress] gets 0..1 as the data is processed.
Future<({Uint8List data, bool compressed})> tryGzip(
  Uint8List data, {
  void Function(double)? onProgress,
}) async {
  final out  = BytesBuilder(copy: false);
  final conv = gzip.encoder.startChunkedConversion(_Collect(out));
  const slice = 256 * 1024;
  for (var i = 0; i < data.length; i += slice) {
    final end = i + slice > data.length ? data.length : i + slice;
    conv.add(Uint8List.sublistView(data, i, end));
    onProgress?.call(end / data.length);
    // Let the screen redraw between slices.
    await Future<void>.delayed(Duration.zero);
  }
  conv.close();
  final packed = out.takeBytes();

  // Only worth the unpacking work if it helps by a meaningful amount.
  if (packed.length < data.length * 0.95) return (data: packed, compressed: true);
  return (data: data, compressed: false);
}

class _Collect implements Sink<List<int>> {
  final BytesBuilder _out;
  _Collect(this._out);
  @override
  void add(List<int> chunk) => _out.add(chunk);
  @override
  void close() {}
}

/// Returns null if [bytes] is a plain text message rather than an attachment.
ParsedAttachment? parseAttachmentFrame(Uint8List bytes) {
  if (bytes.length < 8) return null;
  for (var i = 0; i < 4; i++) {
    if (bytes[i] != _magic[i]) return null;
  }
  try {
    final headerLen = ByteData.sublistView(bytes, 4, 8).getUint32(0);
    if (headerLen > 4096 || 8 + headerLen > bytes.length) return null;
    final h = jsonDecode(utf8.decode(bytes.sublist(8, 8 + headerLen))) as Map<String, dynamic>;
    final data = Uint8List.sublistView(bytes, 8 + headerLen);
    if (data.length > hardMaxBytes) return null;
    return ParsedAttachment(
      _safeKind(h['k'] as String?),
      sanitizeFileName(h['n'] as String? ?? 'file'),
      (h['m'] as String?) ?? 'application/octet-stream',
      data,
      compressed: h['z'] == 1,
      durationMs: (h['d'] as num?)?.toInt() ?? 0,
      album: _safeAlbum(h['g']),
    );
  } catch (_) {
    return null;
  }
}

String _safeAlbum(dynamic v) => (v is String && v.length <= 40 && RegExp(r'^[A-Za-z0-9\-]+$').hasMatch(v)) ? v : '';

String _safeKind(String? k) => (k == 'image' || k == 'video' || k == 'audio') ? k! : 'file';

/// File names come from other people: no paths, no odd characters.
String sanitizeFileName(String name) {
  var n = name.split(RegExp(r'[\\/]')).last
      .replaceAll(RegExp(r'[\x00-\x1F<>:"|?*]'), '_')
      .trim();
  if (n.isEmpty || n == '.' || n == '..') n = 'file';
  if (n.length > 80) {
    final dot = n.lastIndexOf('.');
    final ext = (dot > 0 && n.length - dot <= 10) ? n.substring(dot) : '';
    n = n.substring(0, 80 - ext.length) + ext;
  }
  return n;
}

String guessMime(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  const known = {
    'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png',
    'gif': 'image/gif', 'webp': 'image/webp', 'heic': 'image/heic',
    'pdf': 'application/pdf', 'mp4': 'video/mp4', 'mov': 'video/quicktime',
    'm4v': 'video/x-m4v', 'm4a': 'audio/mp4', 'aac': 'audio/aac', 'mp3': 'audio/mpeg',
    'wav': 'audio/wav', 'ogg': 'audio/ogg', 'opus': 'audio/ogg', '3gp': 'video/3gpp', 'webm': 'video/webm',
    'txt': 'text/plain', 'zip': 'application/zip', 'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  };
  return known[ext] ?? 'application/octet-stream';
}

String kindForMime(String mime) {
  if (mime.startsWith('image/')) return 'image';
  if (mime.startsWith('video/')) return 'video';
  if (mime.startsWith('audio/')) return 'audio';
  return 'file';
}

// ── Storage ──────────────────────────────────────────────────────────────────

/// Call once at startup, before any attachment is shown.
Future<void> initAttachmentFolder() async {
  AttachmentInfo.folder = (await _dir()).path;
}

Future<Directory> _dir() async {
  final base = await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}/attachments');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Saves [data] under a fresh name and returns the path.
Future<String> saveAttachmentBytes(String name, Uint8List data) async {
  final dir  = await _dir();
  final file = File('${dir.path}/${const Uuid().v4()}_${sanitizeFileName(name)}');
  await file.writeAsBytes(data, flush: true);
  return file.path;
}

Future<void> deleteAttachmentFile(String? plaintext) async {
  final info = AttachmentInfo.fromRef(plaintext);
  if (info == null) return;
  try {
    final f = File(info.path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

// ── Photos ───────────────────────────────────────────────────────────────────

/// Re-encodes a photo as JPEG, stepping size and quality down until it is
/// within [photoTargetBytes]. Always returns something within the limit, or
/// throws if even the smallest attempt is too big.
Future<Uint8List> shrinkImage(String path, {void Function(double)? onProgress}) async {
  final plan = photoPlan(AppPrefs.instance.photoQuality);
  for (var i = 0; i < plan.steps.length; i++) {
    final s = plan.steps[i];
    // Progress is by attempt: most photos fit on the first or second.
    onProgress?.call(i / plan.steps.length);
    final out = await FlutterImageCompress.compressWithFile(
      path,
      minWidth:  s.side,
      minHeight: s.side,
      quality:   s.quality,
      format:    CompressFormat.jpeg,
      keepExif:  false, // drops location and camera details
    );
    if (out != null && out.length <= plan.target) {
      onProgress?.call(1);
      return out;
    }
  }
  throw Exception('Could not shrink this photo enough');
}

/// How hard photos are squeezed, from Settings > Photos and files.
({int target, List<({int side, int quality})> steps}) photoPlan(int quality) {
  switch (quality) {
    case 0: // strong: small files, fast
      return (target: 1024 * 1024, steps: const [
        (side: 1600, quality: 70),
        (side: 1280, quality: 60),
        (side: 1024, quality: 50),
        (side: 800, quality: 40),
      ]);
    case 2: // light: close to the original
    case 3: // (original falls back to this when it cannot be sent as it is)
      return (target: 6 * 1024 * 1024, steps: const [
        (side: 4096, quality: 92),
        (side: 3072, quality: 88),
        (side: 2560, quality: 82),
        (side: 2048, quality: 80),
        (side: 1920, quality: 70),
        (side: 1600, quality: 60),
        (side: 1280, quality: 50),
      ]);
    default: // balanced
      return (target: photoTargetBytes, steps: const [
        (side: 2048, quality: 85),
        (side: 1920, quality: 75),
        (side: 1600, quality: 65),
        (side: 1280, quality: 55),
        (side: 1024, quality: 45),
        (side: 800, quality: 40),
      ]);
  }
}

// ── Saving ───────────────────────────────────────────────────────────────────

/// Saves a received attachment where the person expects it: photos and videos
/// to the gallery, everything else through the system "save file" screen.
/// Returns a short message to show, or throws.
Future<String> saveAttachmentToDevice(AttachmentInfo info) async {
  switch (info.kind) {
    case 'image':
      await Gal.putImage(info.path);
      return 'Saved to Photos';
    case 'video':
      await Gal.putVideo(info.path);
      return 'Saved to Photos';
    default:
      final bytes = await File(info.path).readAsBytes();
      final saved = await FilePicker.saveFile(fileName: info.name, bytes: bytes);
      return saved == null ? 'Not saved' : 'Saved';
  }
}
