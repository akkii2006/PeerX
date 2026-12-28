import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import 'package:path_provider/path_provider.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';
import 'cloud_api.dart';
import 'cloud_files_bridge.dart';
import 'cloud_crypto.dart';
import 'cloud_keys.dart';

/// One thing in PeerX Cloud: a file or a folder.
class CloudItem {
  final String id;
  final int size; // on the server (encrypted)
  final int chunks;
  final int at;
  final bool done;
  final String have;
  final CloudMeta meta;
  const CloudItem({required this.id, required this.size, required this.chunks, required this.at, required this.done, required this.have, required this.meta});

  bool get isFolder => meta.isFolder;
  String get name => meta.name;
  bool get isImage => meta.mime.startsWith('image/');
  bool get isVideo => meta.mime.startsWith('video/');
  bool get isMedia => isImage || isVideo;
}

enum UploadState { queued, running, paused, failed }

/// A file on its way up. Kept on the phone so it carries on after a restart.
class CloudUpload {
  CloudUpload({required this.local, required this.name, required this.mime, required this.size, required this.folder, required this.key, this.fileId, this.preview, this.done = 0, this.replaces, this.hidden = false});
  /// PeerX Mail's own (never shown in the browser or the uploads list).
  final bool hidden;

  final String local; // our own copy, so it can't vanish mid-upload
  final String name;
  final String mime;
  final int size;
  final String folder;
  final Uint8List key;
  final Uint8List? preview;
  /// A file with the same name it takes the place of, once it is up.
  final String? replaces;
  String? fileId;
  int done; // pieces sent
  UploadState state = UploadState.queued;
  String error = '';

  int get chunks => cloudLayout(size).chunks;
  double get progress => chunks == 0 ? 0 : done / chunks;

  Map<String, dynamic> toJson() => {
        'l': local, 'n': name, 'm': mime, 's': size, 'f': folder, 'k': base64Encode(key),
        if (fileId != null) 'i': fileId, if (preview != null) 'p': base64Encode(preview!), 'd': done,
        if (state == UploadState.paused) 'paused': true,
        if (replaces != null) 'r': replaces,
        if (hidden) 'h': 1,
      };

  static CloudUpload? fromJson(Object? j) {
    try {
      final m = j as Map;
      return CloudUpload(
        local: m['l'] as String, name: m['n'] as String, mime: m['m'] as String, size: (m['s'] as num).toInt(),
        folder: m['f'] as String, key: base64Decode(m['k'] as String), fileId: m['i'] as String?,
        preview: m['p'] is String ? base64Decode(m['p'] as String) : null, done: (m['d'] as num?)?.toInt() ?? 0,
        replaces: m['r'] as String?,
        hidden: m['h'] == 1,
      )..state = m['paused'] == true ? UploadState.paused : UploadState.queued;
    } catch (_) {
      return null;
    }
  }
}

/// A shared link to one of my files.
class CloudLink {
  final String id, file;
  final int at, expires, max, downloads;
  final String? url; // null if this phone doesn't have its secret part
  const CloudLink({required this.id, required this.file, required this.at, required this.expires, required this.max, required this.downloads, this.url});
}

/// PeerX Cloud on this phone: who is logged in, their files, and what is
/// going up and coming down.
class CloudStore extends ChangeNotifier {
  CloudStore._();
  static final CloudStore instance = CloudStore._();

  /// Replaced in tests.
  static String Function() baseUrl = () => CloudApi.httpsOf(RelayService.defaultRelayUrl);
  static Future<Directory> Function() outboxDir = () async => Directory('${(await getApplicationSupportDirectory()).path}/cloud_outbox');
  static Future<Directory> Function() cacheDir = () async => Directory('${(await getTemporaryDirectory()).path}/cloud');
  /// Where the last file list is kept, so PeerX Cloud opens instantly. The
  /// names and previews in it are still sealed with the account's key.
  static Future<Directory> Function() listDir = () async => getApplicationSupportDirectory();
  static const _secure = FlutterSecureStorage(aOptions: pxAndroidSecure);
  static Future<String?> Function() loadSeed = () => _secure.read(key: 'cloud_seed');
  static Future<void> Function(String? seed) saveSeed = (s) => s == null ? _secure.delete(key: 'cloud_seed') : _secure.write(key: 'cloud_seed', value: s);
  /// Makes a small preview picture of a photo or video, or null.
  static Future<Uint8List?> Function(String path, String mime) makePreview = (_, __) async => null;
  /// Android: keep going in the background while uploads run.
  static void Function(bool on, int left) onUploading = (_, __) {};

  CloudApi? _api;
  CloudApi get api => _api ??= CloudApi(baseUrl());

  @visibleForTesting
  void useApi(CloudApi a) => _api = a;

  CloudKeys? get keys => api.keys;
  bool get loggedIn => keys != null;
  String get id => keys?.id ?? '';

  int quota = 0, used = 0;
  bool mailOff = false;
  /// The admin switched Shield off for this account.
  bool shieldOff = false;
  bool admin = false, linksOff = false;
  List<CloudItem> items = [];
  final uploads = <CloudUpload>[];
  bool loading = false;
  String error = '';
  bool _started = false;

  // ── Logging in ─────────────────────────────────────────────────────────

  /// At app start: log in with a remembered key, if there is one.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final s = await loadSeed();
      if (s == null) return;
      api.keys = await CloudKeys.fromSeed(base64Decode(s));
      unawaited(CloudFilesBridge.loggedIn(s, baseUrl()));
      await _carryOver();
      _loadUploads();
      await _loadCached();
      notifyListeners();
      // The server no longer tracks use, so there are no check-ins; an old
      // build's note of the last one is dropped.
      if (SettingsService().rawString('cloud_seen') != null) unawaited(SettingsService().remove('cloud_seen'));
    } catch (_) {}
  }

  void _apply(Map<String, dynamic> j, {bool fresh = true}) {
    quota = (j['quota'] as num?)?.toInt() ?? quota;
    used = (j['used'] as num?)?.toInt() ?? used;
    admin = j['admin'] == true;
    linksOff = j['linksOff'] == true;
    mailOff = j['mailOff'] == true;
    shieldOff = j['shieldOff'] == true;
  }

  /// Phone data kept under an old "c-" Cloud ID moves to the new "PeerX-" one.
  Future<void> _carryOver() async {
    final k = keys;
    if (k == null) return;
    final s = SettingsService();
    for (final name in ['cloud_uploads_', 'cloud_links_', 'cloud_shorts_']) {
      final old = s.rawString('$name${k.legacyId}');
      if (old != null && s.rawString('$name${k.id}') == null) {
        await s.putString('$name${k.id}', old);
        await s.remove('$name${k.legacyId}');
      }
    }
  }

  Future<File?> _listFile() async {
    final k = keys;
    if (k == null) return null;
    return File('${(await listDir()).path}/cloud_list_${k.id}.json');
  }

  /// The list from last time, shown at once while a fresh one loads.
  Future<void> _loadCached() async {
    try {
      final f = await _listFile();
      if (f == null || !await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _apply(j, fresh: false);
      items = await _itemsOf(j);
    } catch (_) {}
  }

  Future<void> _saveCached(Map<String, dynamic> j) async {
    try {
      final f = await _listFile();
      if (f == null) return;
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(j), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<List<CloudItem>> _itemsOf(Map<String, dynamic> j) async {
    final out = <CloudItem>[];
    for (final f in (j['files'] as List? ?? [])) {
      final m = Map<String, dynamic>.from(f as Map);
      final meta = await CloudMeta.open(keys!.files, m['meta'] as String? ?? '');
      if (meta == null) continue;
      out.add(CloudItem(
        id: m['id'] as String, size: (m['size'] as num).toInt(), chunks: (m['chunks'] as num).toInt(),
        at: (m['at'] as num).toInt(), done: m['done'] == true, have: m['have'] as String? ?? '', meta: meta,
      ));
    }
    return out;
  }

  /// Makes a new account. Returns the keys to show; the account exists then.
  Future<CloudKeys> register(String code, {bool remember = true}) async {
    final k = await CloudKeys.create();
    final j = await api.register(k, code);
    _apply(j);
    if (remember) {
      await saveSeed(base64Encode(k.seed));
      unawaited(CloudFilesBridge.loggedIn(base64Encode(k.seed), baseUrl()));
    }
    items = [];
    notifyListeners();
    return k;
  }

  /// Logs in with a written-down key. [expectId] must match it if given.
  Future<void> login(String keyText, {String expectId = '', bool remember = true}) async {
    final k = await CloudKeys.fromText(keyText);
    if (k == null) throw const CloudError('That key has a typo. Check it and try again');
    if (expectId.trim().isNotEmpty && !k.isId(expectId)) throw const CloudError("That key doesn't belong to this Cloud ID");
    try {
      _apply(await api.login(k));
    } on CloudError catch (e) {
      api.forget();
      if (e.status == 404) throw const CloudError('No account with that key on this server');
      rethrow;
    }
    if (remember) {
      await saveSeed(base64Encode(k.seed));
      unawaited(CloudFilesBridge.loggedIn(base64Encode(k.seed), baseUrl()));
    }
    await _carryOver();
    _loadUploads();
    await refresh();
  }

  /// Forgets the key on this phone. Files stay on the server.
  Future<void> logout() async {
    try {
      final f = await _listFile();
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
    api.forget();
    await saveSeed(null);
    unawaited(CloudFilesBridge.loggedOut());
    for (final u in uploads) {
      _dropLocal(u);
    }
    uploads.clear();
    await _saveUploads();
    items = [];
    quota = used = 0;
    mailOff = false;
    shieldOff = false;
    admin = linksOff = false;
    notifyListeners();
  }

  Future<void> deleteAccount() async {
    await api.deleteAccount();
    await logout();
  }

  // ── Files ──────────────────────────────────────────────────────────────

  Future<void> refresh() async {
    if (!loggedIn) return;
    loading = true;
    error = '';
    notifyListeners();
    try {
      final j = await api.files();
      _apply(j);
      items = await _itemsOf(j);
      await _saveCached(j);
      unawaited(CloudFilesBridge.changed());
      unawaited(_dropLeftoverShares());
      unawaited(_resumeUploads());
    } on CloudError catch (e) {
      error = e.message;
    } catch (_) {
      error = "Can't reach PeerX Cloud. Check your connection";
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  bool _sweptShares = false;

  /// Shared folders on the server with no entry in my list any more (deleted
  /// by an older version, or never finished) are deleted there too. Once a run.
  Future<void> _dropLeftoverShares() async {
    if (_sweptShares || !loggedIn) return;
    _sweptShares = true;
    try {
      final mine = {for (final i in items) if (i.meta.isShared) i.meta.share};
      final j = await api.shareJson('GET', '/cloud/shares');
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final x in (j['shares'] as List? ?? []).cast<Map>()) {
        final id = x['id'] as String? ?? '';
        final at = (x['at'] as num?)?.toInt() ?? now;
        // A brand new one may not be in the list yet.
        if (id.isEmpty || mine.contains(id) || now - at < 10 * 60000) continue;
        try {
          await api.shareJson('POST', '/cloud/shares/$id/delete');
        } catch (_) {}
      }
    } catch (_) {
      _sweptShares = false;
    }
  }

  /// Every name in [folder] (files there and on their way up).
  Set<String> namesIn(String folder) => {
        for (final i in items) if (i.meta.folder == folder && !i.meta.hidden) i.name.toLowerCase(),
        for (final u in uploads) if (u.folder == folder && !u.hidden) u.name.toLowerCase(),
      };

  /// PeerX Mail's own files in Cloud (hidden from the browser).
  List<CloudItem> get hiddenItems => items.where((i) => i.done && i.meta.hidden).toList();

  /// The next free "Photo_1.jpg" style name in [folder].
  String nextName(String folder, String prefix, String ext) => nextFreeName(namesIn(folder), prefix, ext);

  /// Finished files and folders inside [folder] ('' for the top).
  List<CloudItem> inFolder(String folder) {
    final known = {for (final i in items) if (i.isFolder) i.id};
    final out = items.where((i) => i.done && !i.meta.hidden && (i.meta.folder == folder || (folder.isEmpty && i.meta.folder.isNotEmpty && !known.contains(i.meta.folder)))).toList();
    out.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      if (a.isFolder) return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return b.meta.added.compareTo(a.meta.added);
    });
    return out;
  }

  CloudItem? byId(String id) => items.where((i) => i.id == id).firstOrNull;

  Future<void> newFolder(String name, String parent) async {
    final meta = CloudMeta(kind: 'folder', name: name.trim(), folder: parent, added: DateTime.now().millisecondsSinceEpoch);
    await api.newFile(size: 0, chunks: 0, meta: await meta.seal(keys!.files));
    await refresh();
  }

  Future<void> rename(CloudItem item, String name) async {
    await api.setMeta(item.id, await item.meta.copy(name: name.trim()).seal(keys!.files));
    await refresh();
  }

  Future<void> move(Iterable<CloudItem> list, String folder) async {
    for (final i in list) {
      if (i.id == folder || (i.isFolder && _isInside(folder, i.id))) continue; // not into itself
      await api.setMeta(i.id, await i.meta.copy(folder: folder).seal(keys!.files));
    }
    await refresh();
  }

  bool _isInside(String folder, String maybeParent) {
    var cur = folder;
    for (var n = 0; n < 100 && cur.isNotEmpty; n++) {
      if (cur == maybeParent) return true;
      cur = byId(cur)?.meta.folder ?? '';
    }
    return false;
  }

  /// Deletes files and folders (and everything in those folders).
  Future<void> delete(Iterable<CloudItem> list) async {
    final all = <String>{};
    void add(CloudItem i) {
      if (!all.add(i.id)) return;
      if (i.isFolder) {
        for (final c in items.where((x) => x.meta.folder == i.id)) {
          add(c);
        }
      }
    }

    for (final i in list) {
      add(i);
    }
    for (final id in all) {
      // A shared folder goes on the server too, for everyone in it (not just
      // its entry in my list).
      final it = byId(id);
      if (it != null && it.meta.isShared) {
        try {
          await api.shareJson('POST', '/cloud/shares/${it.meta.share}/delete');
        } on CloudError catch (e) {
          if (e.status != 404) rethrow;
        }
      }
      await api.delete(id);
      final cached = await _cacheFor(id);
      if (await cached.exists()) await cached.delete(recursive: true);
    }
    await refresh();
  }

  // ── Uploading ──────────────────────────────────────────────────────────

  bool _pumping = false;

  /// Adds a file to go up. [path] is copied first, so the picker's copy can go.
  Future<String?> upload(String path, {required String name, required String mime, String folder = '', String? replaces, bool hidden = false}) async {
    if (!loggedIn) return 'Log in to PeerX Cloud first';
    final src = File(path);
    if (!await src.exists()) return "Can't read that file";
    final size = await src.length();
    final need = cloudLayout(size).size;
    final pending = uploads.where((u) => u.fileId == null).fold<int>(0, (a, u) => a + cloudLayout(u.size).size);
    if (used + pending + need > quota) return 'Not enough PeerX Cloud left for that';
    final dir = await outboxDir();
    await dir.create(recursive: true);
    final copy = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${name.replaceAll(RegExp(r'[/\\]'), '_')}');
    await src.copy(copy.path);
    Uint8List? preview;
    try {
      if (mime.startsWith('image/') || mime.startsWith('video/') || mime == 'application/pdf') preview = await makePreview(copy.path, mime);
      if (preview != null && preview.length > 48 * 1024) preview = null;
    } catch (_) {}
    uploads.add(CloudUpload(local: copy.path, name: name, mime: mime, size: size, folder: folder, key: randomBytes(32), preview: hidden ? null : preview, replaces: replaces, hidden: hidden));
    await _saveUploads();
    notifyListeners();
    unawaited(_pump());
    return null;
  }

  void pause(CloudUpload u) {
    u.state = UploadState.paused;
    unawaited(_saveUploads());
    notifyListeners();
  }

  void resume(CloudUpload u) {
    u.state = UploadState.queued;
    u.error = '';
    unawaited(_saveUploads());
    notifyListeners();
    unawaited(_pump());
  }

  Future<void> cancel(CloudUpload u) async {
    u.state = UploadState.paused; // stops the loop at the next piece
    uploads.remove(u);
    final id = u.fileId;
    _dropLocal(u);
    await _saveUploads();
    notifyListeners();
    if (id != null) {
      try {
        await api.delete(id);
      } catch (_) {}
      await refresh();
    }
  }

  Future<void> _resumeUploads() async {
    for (final u in uploads) {
      if (u.state == UploadState.failed) u.state = UploadState.queued;
    }
    await _pump();
  }

  Future<void> _pump() async {
    if (_pumping || !loggedIn) return;
    _pumping = true;
    try {
      while (true) {
        final u = uploads.where((x) => x.state == UploadState.queued).firstOrNull;
        if (u == null) break;
        onUploading(true, uploads.length);
        await _send(u);
      }
    } finally {
      _pumping = false;
      onUploading(false, uploads.where((x) => x.state != UploadState.paused).length);
    }
  }

  Future<void> _send(CloudUpload u) async {
    u.state = UploadState.running;
    notifyListeners();
    try {
      if (!await File(u.local).exists()) throw const CloudError('The file to upload is gone');
      final layout = cloudLayout(u.size);
      // Carry on with a file the server already has a start of.
      var have = '';
      if (u.fileId != null) {
        final j = await api.files();
        final f = (j['files'] as List? ?? []).cast<Map>().where((x) => x['id'] == u.fileId).firstOrNull;
        if (f == null) {
          u.fileId = null; // cleared from the server meanwhile: start again
          u.done = 0;
        } else if (f['done'] == true) {
          have = '1' * layout.chunks;
        } else {
          have = f['have'] as String? ?? '';
        }
      }
      if (u.fileId == null) {
        final meta = CloudMeta(kind: 'file', name: u.name, mime: u.mime, size: u.size, folder: u.folder, added: DateTime.now().millisecondsSinceEpoch, key: u.key, preview: u.preview, hidden: u.hidden);
        u.fileId = await api.newFile(size: layout.size, chunks: layout.chunks, meta: await meta.seal(keys!.files));
        used += layout.size; // the server holds the space from now on
        await _saveUploads();
        notifyListeners();
      }
      for (var i = 0; i < layout.chunks; i++) {
        if (u.state != UploadState.running) return; // paused or cancelled
        if (i < have.length && have[i] == '1') {
          u.done = i + 1;
          continue;
        }
        final piece = await cloudSealPiece(u.local, i, u.key);
        await _retry(() => api.putPiece(u.fileId!, i, piece));
        u.done = i + 1;
        if (i % 4 == 3) unawaited(_saveUploads());
        notifyListeners();
      }
      await _retry(() => api.finish(u.fileId!));
      // Replacing a file of the same name: the old one goes now.
      final old = u.replaces;
      if (old != null && old != u.fileId) {
        try {
          await api.delete(old);
        } catch (_) {}
      }
      uploads.remove(u);
      _dropLocal(u);
      await _saveUploads();
      await refresh();
    } on CloudError catch (e) {
      if (u.state == UploadState.running) {
        u.state = UploadState.failed;
        u.error = e.message;
      }
      await _saveUploads();
      notifyListeners();
    } catch (_) {
      if (u.state == UploadState.running) {
        u.state = UploadState.failed;
        u.error = "Couldn't reach PeerX Cloud";
      }
      await _saveUploads();
      notifyListeners();
    }
  }

  /// A cut-off connection gets a couple more tries before giving up.
  Future<T> _retry<T>(Future<T> Function() fn) async {
    for (var n = 0;; n++) {
      try {
        return await fn();
      } on CloudError catch (e) {
        if (e.status != 0 && e.status < 500 && e.status != 429) rethrow;
        if (n >= 2) rethrow;
      } catch (_) {
        if (n >= 2) rethrow;
      }
      await Future<void>.delayed(Duration(seconds: 2 << n));
    }
  }

  void _dropLocal(CloudUpload u) {
    try {
      File(u.local).deleteSync();
    } catch (_) {}
  }

  void _loadUploads() {
    uploads.clear();
    try {
      final raw = jsonDecode(SettingsService().rawString('cloud_uploads_${keys?.id}') ?? '[]') as List;
      for (final j in raw) {
        final u = CloudUpload.fromJson(j);
        if (u != null) uploads.add(u);
      }
    } catch (_) {}
  }

  Future<void> _saveUploads() async {
    if (!loggedIn) return;
    await SettingsService().putString('cloud_uploads_${keys!.id}', jsonEncode([for (final u in uploads) u.toJson()]));
  }

  // ── Downloading ────────────────────────────────────────────────────────

  final downloading = <String, ValueNotifier<double>>{};

  Future<Directory> _cacheFor(String id) async => Directory('${(await cacheDir()).path}/$id');

  /// The file, decrypted on this phone. Downloads it if it isn't here yet.
  Future<File> open(CloudItem item) async {
    final dir = await _cacheFor(item.id);
    final safe = item.name.replaceAll(RegExp(r'[/\\:]'), '_');
    final out = File('${dir.path}/${safe.isEmpty ? 'file' : safe}');
    if (await out.exists() && await out.length() == item.meta.size) return out;
    final key = item.meta.key;
    if (key == null) throw const CloudError("That file can't be opened");
    await dir.create(recursive: true);
    final progress = downloading.putIfAbsent(item.id, () => ValueNotifier(0));
    final tmp = File('${out.path}.part');
    final sink = tmp.openWrite();
    try {
      for (var i = 0; i < item.chunks; i++) {
        final blob = await _retry(() => api.getPiece(item.id, i));
        final plain = await cloudOpen(key, blob);
        sink.add(plain);
        progress.value = (i + 1) / item.chunks;
      }
      await sink.close();
      if (await tmp.length() != item.meta.size) throw const CloudError('That file came down damaged. Try again');
      await tmp.rename(out.path);
      unawaited(_fillPreview(item, out.path));
      return out;
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        await tmp.delete();
      } catch (_) {}
      if (e is CloudError) rethrow;
      throw const CloudError("Couldn't download that. Try again");
    } finally {
      downloading.remove(item.id);
      notifyListeners();
    }
  }

  /// A file added without a picture (from the Files app, say) gets one the
  /// first time it is opened here, so it shows a preview from then on.
  Future<void> _fillPreview(CloudItem item, String path) async {
    final m = item.meta;
    if (m.preview != null || m.isFolder || !loggedIn) return;
    if (!(m.mime.startsWith('image/') || m.mime.startsWith('video/') || m.mime == 'application/pdf')) return;
    try {
      var p = await makePreview(path, m.mime);
      if (p != null && p.length > 48 * 1024) p = null;
      if (p == null) return;
      await api.setMeta(item.id, await m.copy(preview: p).seal(keys!.files));
      await refresh();
    } catch (_) {}
  }

  // ── Links ──────────────────────────────────────────────────────────────

  Map<String, String> _frags() {
    try {
      return Map<String, String>.from(jsonDecode(SettingsService().rawString('cloud_links_${keys?.id}') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  /// Shared links always use this address (never the private one).
  static String publicBase = 'https://public.peerx.win';

  String linkUrl(String id, String fragment) => '$publicBase/s/$id#$fragment';

  Future<String> share(CloudItem item, {Duration? expiresIn, int maxDownloads = 0, String password = ''}) async {
    final key = item.meta.key;
    if (key == null || item.isFolder) throw const CloudError("Folders can't be shared");
    final s = await cloudLinkSecrets(fileKey: key, name: item.name, mime: item.meta.mime, size: item.meta.size, password: password);
    final expires = expiresIn == null ? 0 : DateTime.now().add(expiresIn).millisecondsSinceEpoch;
    final id = await api.newLink(file: item.id, expires: expires, max: maxDownloads, lmeta: s.lmeta);
    final frags = _frags()..[id] = s.fragment;
    await SettingsService().putString('cloud_links_${keys!.id}', jsonEncode(frags));
    return linkUrl(id, s.fragment);
  }

  Future<List<CloudLink>> links() async {
    final frags = _frags();
    final out = <CloudLink>[];
    for (final l in await api.links()) {
      final id = l['id'] as String;
      out.add(CloudLink(
        id: id, file: l['file'] as String, at: (l['at'] as num).toInt(), expires: (l['expires'] as num).toInt(),
        max: (l['max'] as num).toInt(), downloads: (l['downloads'] as num).toInt(),
        url: frags[id] == null ? null : linkUrl(id, frags[id]!),
      ));
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  Future<void> unshare(String linkId) async {
    await api.deleteLink(linkId);
    final frags = _frags()..remove(linkId);
    await SettingsService().putString('cloud_links_${keys!.id}', jsonEncode(frags));
  }

  // ── Invites I sent (on this phone only) ────────────────────────────────

  /// Who each invite code went to: code -> PeerX contact id.
  Map<String, String> get sentInvites {
    try {
      return Map<String, String>.from(jsonDecode(SettingsService().rawString('cloud_sent_invites') ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> noteInviteSent(String code, String to) async {
    final m = sentInvites..[code] = to;
    await SettingsService().putString('cloud_sent_invites', jsonEncode(m));
  }

  @visibleForTesting
  void resetForTests() {
    _api = null;
    _sweptShares = false;
    _started = false;
    items = [];
    uploads.clear();
    downloading.clear();
    quota = used = 0;
    mailOff = false;
    shieldOff = false;
    admin = linksOff = false;
    error = '';
    _pumping = false;
  }
}


/// "Photo_1.jpg", "Photo_2.jpg"... the number after the highest already in
/// [names] (lower case), so nothing is overwritten.
String nextFreeName(Set<String> names, String prefix, String ext) {
  final re = RegExp('^${RegExp.escape(prefix.toLowerCase())}_(\\d+)\\.');
  var n = 0;
  for (final x in names) {
    final m = re.firstMatch(x);
    if (m != null) n = n > int.parse(m.group(1)!) ? n : int.parse(m.group(1)!);
  }
  return '${prefix}_${n + 1}.$ext';
}

/// "report.pdf" -> "report_1.pdf" (or _2, ...), whichever is free in [names].
String keepBothName(Set<String> names, String name) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var i = 1;; i++) {
    final c = '${base}_$i$ext';
    if (!names.contains(c.toLowerCase())) return c;
  }
}

/// The picked file's extension, lower case ("jpg" if it has none).
String extOf(String name, {String fallback = 'jpg'}) {
  final dot = name.lastIndexOf('.');
  final e = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  return e.isEmpty || e.length > 5 ? fallback : e;
}
