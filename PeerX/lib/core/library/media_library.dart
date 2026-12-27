import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:video_compress/video_compress.dart';

enum LibKind { gif, sticker, clip }

extension LibKindInfo on LibKind {
  String get folder => name;
  String get label => switch (this) { LibKind.gif => 'GIFs', LibKind.sticker => 'Stickers', LibKind.clip => 'Clips' };
}

/// The GIFs, stickers and clips kept on this phone. Nothing here leaves the
/// phone until you send one. Stickers and clips travel as ordinary photos and
/// videos with a special name, so older versions still show them.
class MediaLibrary {
  MediaLibrary._();
  static final MediaLibrary instance = MediaLibrary._();

  Future<Directory> _dir(LibKind k) async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/library/${k.folder}');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<List<File>> list(LibKind k) async {
    final d = await _dir(k);
    final files = <File>[for (final e in await d.list().toList()) if (e is File) e];
    files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files;
  }

  static String extOf(String path) {
    final i = path.lastIndexOf('.');
    return i < 0 ? '' : path.substring(i + 1).toLowerCase();
  }

  Future<File> add(LibKind k, Uint8List bytes, String ext) async {
    final f = File('${(await _dir(k)).path}/${const Uuid().v4()}.$ext');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> remove(File f) async {
    try {
      await f.delete();
    } catch (_) {}
  }

  /// A short, silent, looping clip made from a video: at most 8 seconds, small.
  Future<File?> makeClip(String videoPath, {int seconds = 8}) async {
    try {
      final info = await VideoCompress.compressVideo(
        videoPath,
        quality: VideoQuality.LowQuality,
        includeAudio: false,
        frameRate: 15,
        startTime: 0,
        duration: seconds,
        deleteOrigin: false,
      );
      final out = info?.file;
      if (out == null) return null;
      final bytes = await out.readAsBytes();
      return await add(LibKind.clip, bytes, 'mp4');
    } catch (_) {
      return null;
    } finally {
      VideoCompress.deleteAllCache();
    }
  }
}

String mimeForExt(String ext) => switch (ext) {
      'gif' => 'image/gif',
      'webp' => 'image/webp',
      'png' => 'image/png',
      'mp4' => 'video/mp4',
      _ => 'image/jpeg',
    };

const stickerPrefix = 'sticker_';
const clipPrefix = 'clip_';
bool isStickerName(String n) => n.startsWith(stickerPrefix);
bool isClipName(String n) => n.startsWith(clipPrefix);
