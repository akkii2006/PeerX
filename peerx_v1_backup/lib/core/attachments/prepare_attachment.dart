import 'dart:io';
import 'dart:typed_data';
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
const _maxFileToRead = 100 * 1024 * 1024;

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
}) async {
  final cleanName = sanitizeFileName(name);
  final mime      = guessMime(cleanName);

  if (kindForMime(mime) == 'image') {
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

// ── Photos ───────────────────────────────────────────────────────────────────

Future<PreparedAttachment> _photo(String path, String name, ProgressCallback onProgress) async {
  onProgress(compressingLabel, 0);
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
  final packed = await tryGzip(raw, onProgress: (v) => onProgress(compressingLabel, v));
  final wireSize = packed.data.length;

  if (wireSize > fileTargetBytes) {
    if (wireSize > hardMaxBytes) {
      throw AttachmentRefused(
          'This file is ${formatSize(wireSize)} even after compressing. The limit is ${formatSize(hardMaxBytes)}.');
    }
    final ok = await confirmLarge(
        'This file couldn\'t be made smaller than ${formatSize(wireSize)}. '
        'It may take a while to send.');
    if (!ok) throw const AttachmentRefused('Cancelled');
  }

  return PreparedAttachment(
    kind: 'file', name: name, mime: mime,
    data: raw, wireData: packed.data, compressed: packed.compressed,
  );
}
