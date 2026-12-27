import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import '../settings/settings_service.dart';
import 'cloud_api.dart';
import 'cloud_crypto.dart';
import 'cloud_store.dart';

/// Shared folders in PeerX Cloud.
///
/// Each has its own random key, which the server never sees: it goes to
/// people in a PeerX message (a card) or after "#" in an invite link. People
/// in a folder need no PeerX Cloud account and never give their PeerX ID: the
/// server hands them a random member ID and secret when they join. Whatever
/// they add counts toward the owner's storage.
///
///   folder card = a piece sealed with the folder key: {n: name, o: owner}
///   item meta   = CloudMeta sealed with the folder key, with `by` (a name)
const folderInvitePrefix = '\u0016cfold:';
const cloudWebBase = 'https://cloud.peerx.win';

String _b64u(List<int> b) => base64Url.encode(b).replaceAll('=', '');
Uint8List _unb64u(String s) => base64Url.decode(base64Url.normalize(s));

/// An invite to a shared folder, as a card in a PeerX chat.
class FolderInvite {
  final String invite, name;
  final Uint8List key;
  const FolderInvite(this.invite, this.key, this.name);

  String encode() => '$folderInvitePrefix${jsonEncode({'i': invite, 'k': _b64u(key), 'n': name})}';

  static FolderInvite? parse(String? text) {
    if (text == null || !text.startsWith(folderInvitePrefix)) return null;
    try {
      final j = jsonDecode(text.substring(folderInvitePrefix.length)) as Map;
      final i = j['i'], k = j['k'], n = j['n'];
      if (i is! String || i.length > 20 || k is! String || n is! String) return null;
      final key = _unb64u(k);
      if (key.length != 32) return null;
      return FolderInvite(i, key, n.length > 80 ? n.substring(0, 80) : n);
    } catch (_) {
      return null;
    }
  }

  static const preview = 'Shared folder';
}

/// A shared folder this phone can open: its own, or one it joined.
class SharedFolder {
  final String id;
  final Uint8List key;
  String name, owner;
  /// "id.secret" when joined as a member; null for my own.
  final String? member;
  SharedFolder({required this.id, required this.key, required this.name, this.owner = '', this.member});
  bool get mine => member == null;

  Map<String, dynamic> toJson() => {'s': id, 'k': base64Encode(key), 'n': name, 'o': owner, 'm': member};
  static SharedFolder? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return SharedFolder(id: j['s'] as String, key: base64Decode(j['k'] as String), name: j['n'] as String? ?? '', owner: j['o'] as String? ?? '', member: j['m'] as String?);
    } catch (_) {
      return null;
    }
  }
}

/// One thing in a shared folder.
class SharedItem {
  final String id;
  final int size, chunks, at;
  final bool done, mine;
  final CloudMeta meta;
  const SharedItem({required this.id, required this.size, required this.chunks, required this.at, required this.done, required this.mine, required this.meta});
  bool get isFolder => meta.isFolder;
  String get name => meta.name;
}

class CloudShares extends ChangeNotifier {
  CloudShares._();
  static final instance = CloudShares._();

  static const _secure = FlutterSecureStorage(aOptions: pxAndroidSecure);
  static Future<String?> Function() loadJoined = () => _secure.read(key: 'cloud_joined');
  static Future<void> Function(String) saveJoined = (s) => _secure.write(key: 'cloud_joined', value: s);
  /// Replaced in tests.
  static CloudApi Function() apiOf = () => CloudStore.instance.api;

  final joined = <SharedFolder>[];
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final l = jsonDecode(await loadJoined() ?? '[]') as List;
      joined
        ..clear()
        ..addAll([for (final j in l) SharedFolder.fromJson(j)].whereType<SharedFolder>());
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveJoined() => saveJoined(jsonEncode([for (final f in joined) f.toJson()]));

  String get _myName {
    final n = SettingsService().displayName.trim();
    return n.isEmpty ? 'Someone' : n;
  }

  // ── Owner ──────────────────────────────────────────────────────────────

  /// Makes a shared folder inside my folder [parent]. It shows in my list as a
  /// folder holding its id and key.
  Future<void> create(String name, String parent) async {
    final store = CloudStore.instance;
    final key = randomBytes(32);
    final card = base64Encode(await cloudSeal(key, Uint8List.fromList(utf8.encode(jsonEncode({'n': name.trim(), 'o': _myName})))));
    final j = await store.api.shareJson('POST', '/cloud/shares', body: {'meta': card});
    final sid = j['id'] as String;
    final meta = CloudMeta(kind: 'folder', name: name.trim(), folder: parent, added: DateTime.now().millisecondsSinceEpoch, share: sid, shareKey: key);
    await store.api.newFile(size: 0, chunks: 0, meta: await meta.seal(store.keys!.files));
    await store.refresh();
  }

  /// A shared folder from my own list.
  SharedFolder own(CloudItem item) => SharedFolder(id: item.meta.share, key: item.meta.shareKey!, name: item.name, owner: _myName);

  /// An invite: [max] people, until [expires]. Returns the invite id.
  Future<String> invite(SharedFolder f, {required DateTime expires, int max = 1}) async {
    final j = await apiOf().shareJson('POST', '/cloud/shares/${f.id}/invite', body: {'expires': expires.millisecondsSinceEpoch, 'max': max});
    return j['id'] as String;
  }

  String inviteLink(SharedFolder f, String invite) => '$cloudWebBase/f/$invite#k=${_b64u(f.key)}';

  Future<Map<String, dynamic>> people(SharedFolder f) => apiOf().shareJson('GET', '/cloud/shares/${f.id}/people');
  Future<void> removeMember(SharedFolder f, String member) => apiOf().shareJson('POST', '/cloud/shares/${f.id}/remove', body: {'member': member});
  Future<void> cancelInvite(SharedFolder f, String invite) => apiOf().shareJson('POST', '/cloud/shares/${f.id}/uninvite', body: {'invite': invite});

  /// Deletes the shared folder, everything in it, and its entry in my list.
  Future<void> deleteShare(CloudItem item) async {
    // CloudStore.delete removes it on the server as well.
    await CloudStore.instance.delete([item]);
  }

  // ── Joining ────────────────────────────────────────────────────────────

  /// Joins with an invite (from a card or a link). Returns the folder.
  Future<SharedFolder> join(String invite, Uint8List key) async {
    await load();
    final j = await apiOf().join(invite);
    final sid = j['share'] as String;
    var name = 'Shared folder', owner = '';
    try {
      final card = jsonDecode(utf8.decode(await cloudOpen(key, base64Decode(j['meta'] as String)))) as Map;
      name = card['n'] as String? ?? name;
      owner = card['o'] as String? ?? '';
    } catch (_) {}
    final f = SharedFolder(id: sid, key: key, name: name, owner: owner, member: '${j['member']}.${j['secret']}');
    joined
      ..removeWhere((x) => x.id == sid)
      ..insert(0, f);
    await _saveJoined();
    notifyListeners();
    return f;
  }

  bool hasJoined(String sid) => joined.any((f) => f.id == sid);

  /// Drops a folder from my list without asking the server (it's gone).
  Future<void> forget(SharedFolder f) async {
    joined.removeWhere((x) => x.id == f.id);
    await _saveJoined();
    notifyListeners();
  }

  Future<void> leave(SharedFolder f) async {
    try {
      await apiOf().shareJson('POST', '/pub/f/${f.id}/leave', member: f.member);
    } catch (_) {}
    joined.removeWhere((x) => x.id == f.id);
    await _saveJoined();
    notifyListeners();
  }

  // ── Inside a folder ────────────────────────────────────────────────────

  Future<({List<SharedItem> items, int room})> list(SharedFolder f) async {
    final j = await apiOf().shareJson('GET', '/pub/f/${f.id}', member: f.member);
    try {
      final card = jsonDecode(utf8.decode(await cloudOpen(f.key, base64Decode(j['meta'] as String)))) as Map;
      final n = card['n'] as String?;
      if (n != null && n.isNotEmpty && n != f.name && !f.mine) {
        f.name = n;
        unawaited(_saveJoined());
      }
    } catch (_) {}
    final out = <SharedItem>[];
    for (final x in (j['files'] as List? ?? [])) {
      final m = Map<String, dynamic>.from(x as Map);
      if (m['done'] != true) continue;
      final meta = await CloudMeta.open(f.key, m['meta'] as String? ?? '');
      if (meta == null) continue;
      out.add(SharedItem(
        id: m['id'] as String, size: (m['size'] as num).toInt(), chunks: (m['chunks'] as num).toInt(), at: (m['at'] as num).toInt(),
        done: true, mine: m['mine'] == true, meta: meta,
      ));
    }
    return (items: out, room: (j['room'] as num?)?.toInt() ?? 0);
  }

  /// Renames something in a shared folder (mine, or anything in my own folder).
  Future<void> rename(SharedFolder f, SharedItem item, String name) async {
    await apiOf().shareJson('POST', '/pub/f/${f.id}/files/${item.id}/meta', body: {'meta': await item.meta.copy(name: name.trim()).seal(f.key)}, member: f.member);
  }

  Future<void> newFolder(SharedFolder f, String name, String parent) async {
    final meta = CloudMeta(kind: 'folder', name: name.trim(), folder: parent, added: DateTime.now().millisecondsSinceEpoch, by: _myName);
    await apiOf().shareJson('POST', '/pub/f/${f.id}/files', body: {'size': 0, 'chunks': 0, 'meta': await meta.seal(f.key)}, member: f.member);
  }

  /// Adds a file. [progress] goes from 0 to 1.
  Future<void> upload(SharedFolder f, String path, {required String name, required String mime, String parent = '', void Function(double)? progress}) async {
    final api = apiOf();
    final size = await File(path).length();
    final layout = cloudLayout(size);
    final key = randomBytes(32);
    Uint8List? preview;
    try {
      if (mime.startsWith('image/') || mime.startsWith('video/') || mime == 'application/pdf') preview = await CloudStore.makePreview(path, mime);
      if (preview != null && preview.length > 48 * 1024) preview = null;
    } catch (_) {}
    final meta = CloudMeta(kind: 'file', name: name, mime: mime, size: size, folder: parent, added: DateTime.now().millisecondsSinceEpoch, key: key, by: _myName, preview: preview);
    final j = await api.shareJson('POST', '/pub/f/${f.id}/files', body: {'size': layout.size, 'chunks': layout.chunks, 'meta': await meta.seal(f.key)}, member: f.member);
    final id = j['id'] as String;
    try {
      for (var i = 0; i < layout.chunks; i++) {
        final piece = await cloudSealPiece(path, i, key);
        await api.sharePut('/pub/f/${f.id}/files/$id/c/$i', piece, member: f.member);
        progress?.call((i + 1) / layout.chunks);
      }
      await api.shareJson('POST', '/pub/f/${f.id}/files/$id/done', member: f.member);
    } catch (_) {
      try {
        await api.shareJson('POST', '/pub/f/${f.id}/files/$id/delete', member: f.member);
      } catch (_) {}
      rethrow;
    }
  }

  /// The file, decrypted on this phone.
  Future<File> open(SharedFolder f, SharedItem item, {void Function(double)? progress}) async {
    final dir = Directory('${(await CloudStore.cacheDir()).path}/shared_${item.id}');
    final safe = item.name.replaceAll(RegExp(r'[/\\:]'), '_');
    final out = File('${dir.path}/${safe.isEmpty ? 'file' : safe}');
    if (await out.exists() && await out.length() == item.meta.size) return out;
    final key = item.meta.key;
    if (key == null) throw const CloudError("That file can't be opened");
    await dir.create(recursive: true);
    final tmp = File('${out.path}.part');
    final sink = tmp.openWrite();
    try {
      for (var i = 0; i < item.chunks; i++) {
        final blob = await apiOf().shareGet('/pub/f/${f.id}/files/${item.id}/c/$i', member: f.member);
        sink.add(await cloudOpen(key, blob));
        progress?.call((i + 1) / item.chunks);
      }
      await sink.close();
      if (await tmp.length() != item.meta.size) throw const CloudError('That file came down damaged. Try again');
      await tmp.rename(out.path);
      return out;
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        await tmp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// Deletes things I added (or anything, in my own folder), and what's inside.
  Future<void> delete(SharedFolder f, List<SharedItem> all, SharedItem item) async {
    final ids = <String>{};
    void add(SharedItem i) {
      if (!ids.add(i.id)) return;
      for (final c in all.where((x) => x.meta.folder == i.id)) {
        add(c);
      }
    }

    add(item);
    for (final id in ids) {
      try {
        await apiOf().shareJson('POST', '/pub/f/${f.id}/files/$id/delete', member: f.member);
      } on CloudError catch (e) {
        if (id == item.id || e.status != 403) rethrow;
      }
    }
  }

  @visibleForTesting
  void resetForTests() {
    joined.clear();
    _loaded = false;
  }
}
