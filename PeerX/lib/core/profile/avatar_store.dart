import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../settings/settings_service.dart';

/// A picture you choose for a contact. It is kept on this phone only: the
/// other person never sees it and it is never sent anywhere.
class AvatarStore {
  AvatarStore._();

  /// Bumped whenever any picture changes, so screens showing one redraw.
  static final changes = ValueNotifier<int>(0);

  static String? _folder;

  /// Call once at startup. Only the file name is saved with a contact, since
  /// iOS can move the app's storage folder when it updates.
  static Future<void> init() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/avatars');
    if (!await dir.exists()) await dir.create(recursive: true);
    _folder = dir.path;
  }

  /// Where [deviceId]'s picture is on this phone, or null if there isn't one.
  static String? pathFor(String deviceId) {
    final name = SettingsService().avatarFile(deviceId);
    if (name == null || _folder == null) return null;
    final file = '$_folder/${name.split(RegExp(r'[\\/]')).last}';
    return File(file).existsSync() ? file : null;
  }

  // ── Group pictures everyone sees (set by the group's owner) ──────────────

  /// The picture the owner set for [groupId], or null. A picture you chose for
  /// yourself (see [pathFor]) is shown instead of this one.
  static String? sharedPathFor(String groupId) {
    // A group's picture from its owner, or the picture a contact shared.
    final name = SettingsService().rawString('gpic_file_$groupId') ?? SettingsService().rawString('tpic_file_$groupId');
    if (name == null || _folder == null) return null;
    if (name.isEmpty) return null;
    final file = '$_folder/$name';
    return File(file).existsSync() ? file : null;
  }

  /// Saves the picture [peerId] shared with me ([bytes] null removes it).
  static Future<void> saveTheirs(String peerId, String version, List<int>? bytes) async {
    if (_folder == null) return;
    final s = SettingsService();
    final old = s.rawString('tpic_file_$peerId');
    if (bytes == null) {
      await s.putString('tpic_file_$peerId', '');
      await s.putString('tpic_v_$peerId', '');
    } else {
      final name = 'their_${peerId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File('$_folder/$name').writeAsBytes(bytes, flush: true);
      await s.putString('tpic_file_$peerId', name);
      await s.putString('tpic_v_$peerId', version);
    }
    if (old != null && old.isNotEmpty) {
      try { await File('$_folder/$old').delete(); } catch (_) {}
    }
    changes.value++;
  }

  static String theirVersion(String peerId) => SettingsService().rawString('tpic_v_$peerId') ?? '';

  /// A small copy of my own picture for sending (about 15 to 25 KB).
  static Future<List<int>?> smallCopyOfMine(String myId) async {
    final path = pathFor(myId);
    if (path == null) return null;
    return FlutterImageCompress.compressWithFile(path, minWidth: 256, minHeight: 256, quality: 70, format: CompressFormat.jpeg, keepExif: false);
  }

  static String? fileNameFor(String id) => SettingsService().avatarFile(id);

  static int sharedVersion(String groupId) {
    final v = SettingsService().rawString('gpic_v_$groupId');
    return int.tryParse(v ?? '') ?? 0;
  }

  /// Saves the owner's picture, if it is newer than the one we have.
  static Future<bool> saveShared(String groupId, int version, List<int> jpeg) async {
    if (_folder == null || version <= sharedVersion(groupId)) return false;
    final name = 'group_${groupId}_$version.jpg';
    await File('$_folder/$name').writeAsBytes(jpeg, flush: true);
    final old = sharedPathFor(groupId);
    await SettingsService().putString('gpic_file_$groupId', name);
    await SettingsService().putString('gpic_v_$groupId', '$version');
    if (old != null) {
      try { await File(old).delete(); } catch (_) {}
    }
    changes.value++;
    return true;
  }

  /// Lets the owner pick a photo and returns it as a small JPEG, or null.
  static Future<List<int>?> pickSmallJpeg() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return null;
    return FlutterImageCompress.compressWithFile(
      picked.path,
      minWidth:  320,
      minHeight: 320,
      quality:   78,
      format:    CompressFormat.jpeg,
      keepExif:  false,
    );
  }

  /// Lets the person pick a photo for [deviceId]. Returns true if one was set.
  static Future<bool> choose(String deviceId) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || _folder == null) return false;

    // A small square-ish JPEG is plenty for an avatar and keeps the list fast.
    final bytes = await FlutterImageCompress.compressWithFile(
      picked.path,
      minWidth:  384,
      minHeight: 384,
      quality:   82,
      format:    CompressFormat.jpeg,
      keepExif:  false,
    );
    if (bytes == null) return false;

    // A new file name each time, so an old picture is never shown from cache.
    final name = '${deviceId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File('$_folder/$name').writeAsBytes(bytes, flush: true);

    final old = pathFor(deviceId);
    await SettingsService().setAvatarFile(deviceId, name);
    if (old != null) {
      try { await File(old).delete(); } catch (_) {}
    }
    changes.value++;
    return true;
  }

  static Future<void> remove(String deviceId) async {
    final old = pathFor(deviceId);
    await SettingsService().setAvatarFile(deviceId, null);
    if (old != null) {
      try { await File(old).delete(); } catch (_) {}
    }
    changes.value++;
  }
}
