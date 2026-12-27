import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../core/crypto/crypto_service.dart';
import 'pz_avatar.dart';
import 'pz_client.dart';
import 'pz_models.dart';
import 'pz_rank.dart';
import 'pz_theme.dart' show pzAccents, setPzAccent;

export 'pz_client.dart' show PzApiError;
export 'pz_models.dart';

/// What PeerZ needs from the phone it runs on. The app gives the real one;
/// tests give one that lives in memory, so two whole PeerZ users can be run
/// against a real server.
abstract class PzHost {
  String read(String key);
  Future<void> write(String key, String value);
  bool get on;
  void setOn(bool v);
  Future<Directory> dir();
  String get serverUrl;
  Future<String?> readKeys();
  Future<void> writeKeys(String? json);
  String? get pushToken;

  // ── My PeerX side, for adding a PeerZ friend there ──
  /// My PeerX ID. It only ever leaves encrypted, and only when I allow it.
  String get peerxId => '';
  /// Sends an ordinary PeerX contact request to [id].
  Future<void> addOnPeerx(String id) async {}
  /// Accept the PeerX request from [id], now or when it arrives.
  Future<void> expectFromPeerx(String id) async {}
  String? get platform;
  bool get foreground;
  String get fallbackName; // my PeerX name, to prefill
  String contactName(String id);

  /// Something the notification extension needs has changed.
  void snapshotChanged();
  Future<void> notify(String from, String body, PzTarget target);
  /// A PeerZ message arrived while the app is open: a banner inside the app.
  void banner(String from, String title, String body, PzTarget target) {}
  Future<({File file, String ext, int durationMs})> prepare(File source);
  Future<bool> saveToGallery(String path, bool video);
  void log(Object error, StackTrace stack);

  /// Runs once before anything saved is read.
  Future<void> beforeLoad() async {}

  /// Locks and unlocks what is saved on this phone.
  Future<String> sealStore(String plain) async => plain;
  Future<String> openStore(String stored) async => stored;

  /// A tiny picture of a photo or video, or null.
  Future<Uint8List?> thumbnail(File source, bool video) async => null;
}

const _uuid = Uuid();
String _newId() => _uuid.v4().replaceAll('-', '').substring(0, 16);

/// PeerZ: following, stories, posts, blogs, chat and Pzzz. It has its own ID
/// on the server. What goes up there is locked on this phone first.
class PeerZBase extends ChangeNotifier {
  final PzHost host;
  PeerZBase(this.host);

  /// Bumped when a PeerZ notification is tapped: the app shows the PeerZ tab.
  final openTab = ValueNotifier<int>(0);
  PzTarget? target;

  final friends = <String, PzFriend>{}; // everyone I know on PeerZ
  final items = <PzItem>[];
  final stories = <PzStory>[];
  final posts = <PzPost>[];
  Set<String> blocked = {};

  /// PeerX contacts who told me their PeerZ name: PeerZ id to PeerX id.
  final contacts = <String, String>{};

  PzKeys? keys;
  PzClient? client;
  final _myKeys = <int, List<int>>{}; // my content keys, by version
  final _theirKeys = <String, Map<int, List<int>>>{};
  final _outbox = <Map<String, dynamic>>[];
  final typingUntil = <String, int>{};
  final progress = <String, double>{}; // files on their way here, 0..1
  Timer? _save, _tick, _sweep, _poke;
  Future<void>? _loading;
  bool _loaded = false;
  String problem = ''; // shown when the server can't be used

  // ── Settings ──────────────────────────────────────────────────────────────

  bool get enabled => host.on;
  bool get online => client?.connected ?? false;
  String get me => keys?.id ?? '';
  String get username => host.read('pz_username');
  bool get registered => username.isNotEmpty;
  bool get notifications => host.read('pz_notif') != '0';
  bool get findMe => host.read('pz_find') != '0';
  bool get fullScreen => host.read('pz_full') == '1';
  /// For You is always there now (an "off" from an older build is ignored).
  bool get forYouOn => true;

  /// The older layout: Stories, Posts and Blog as their own pages.
  bool get separateTabs => host.read('pz_tabs') == '1';
  Future<void> setSeparateTabs(bool v) async {
    await host.write('pz_tabs', v ? '1' : '0');
    notifyListeners();
  }

  /// The page PeerZ opens on: chats, camera, foryou, stories, posts or blog.
  String get startPage {
    final v = host.read('pz_start');
    const all = ['chats', 'camera', 'foryou', 'stories', 'posts', 'blog'];
    if (!all.contains(v)) return 'camera';
    // Stories, Posts and Blog are pages only in the older layout.
    if (!separateTabs && (v == 'stories' || v == 'posts' || v == 'blog')) return 'foryou';
    return v;
  }

  Future<void> setStartPage(String v) async {
    await host.write('pz_start', v);
    notifyListeners();
  }

  /// For You's order: "top" (worked out for me) or "latest".
  bool get feedLatest => host.read('pz_sort') == 'latest';
  Future<void> setFeedLatest(bool v) async {
    await host.write('pz_sort', v ? 'latest' : 'top');
    notifyListeners();
  }

  // ── What For You learns (stays on this phone) ──

  PzSignals? _signals;
  Timer? _sigSave;
  PzSignals get signals => _signals ??= PzSignals.decode(host.read('pz_sig'));

  void _sigChanged() {
    _sigSave?.cancel();
    _sigSave = Timer(const Duration(seconds: 3), () => host.write('pz_sig', signals.encode()));
  }

  static PzKind kindOf(PzPost p) => p.blog ? PzKind.blog : (p.media.any(PzPost.isVideoPath) ? PzKind.video : PzKind.photo);

  /// A post was on screen in For You for [ms].
  void noteLooked(PzPost p, int ms) {
    if (p.from == me) return;
    signals.looked(p.from, kindOf(p), ms, DateTime.now().millisecondsSinceEpoch);
    _sigChanged();
  }

  /// A post or blog was opened.
  void noteOpened(PzPost p) {
    if (p.from == me) return;
    signals.opened(p.from, kindOf(p), DateTime.now().millisecondsSinceEpoch);
    _sigChanged();
  }

  /// Someone's profile was opened.
  void noteProfile(String id) {
    if (id == me || id.isEmpty) return;
    signals.profileOpened(id, DateTime.now().millisecondsSinceEpoch);
    _sigChanged();
  }

  /// My own posts and blogs from this date in an earlier year.
  List<PzPost> onThisDayPosts([DateTime? today]) =>
      onThisDay([for (final p in posts) if (p.from == me && p.ready) p], (p) => p.at, today ?? DateTime.now());

  /// The On this day card was put away today.
  bool get onThisDayDismissed => host.read('pz_otd') == _today();
  Future<void> dismissOnThisDay() async {
    await host.write('pz_otd', _today());
    notifyListeners();
  }

  static String _today() {
    final d = DateTime.now();
    return '${d.year}-${d.month}-${d.day}';
  }
  Set<String> get quietKinds => host.read('pz_nq').split(',').where((e) => e.isNotEmpty).toSet();
  Set<String> get mutedPosts => host.read('pz_pm').split(',').where((e) => e.isNotEmpty).toSet();
  int get accentIndex => (int.tryParse(host.read('pz_accent')) ?? 0).clamp(0, pzAccents.length - 1);
  String get myBio => host.read('pz_bio').trim();
  String get myName {
    final n = host.read('pz_name').trim();
    return n.isNotEmpty ? n : host.fallbackName;
  }

  AvatarCfg get myAvatar => AvatarCfg.parse(host.read('pz_avatar')) ?? AvatarCfg.fromName(me.isEmpty ? host.fallbackName : me);

  Future<void> setAccent(int i) async {
    setPzAccent(i);
    await host.write('pz_accent', '$i');
    notifyListeners();
  }

  Future<void> setFullScreen(bool v) async {
    await host.write('pz_full', v ? '1' : '0');
    notifyListeners();
  }

  Future<void> setAlertKind(String kind, bool on) async {
    final q = quietKinds;
    on ? q.remove(kind) : q.add(kind);
    await host.write('pz_nq', q.join(','));
    _prefsChanged();
  }

  Future<void> setPostMuted(String postId, bool muted) async {
    final m = mutedPosts;
    muted ? m.add(postId) : m.remove(postId);
    m.removeWhere((id) => !posts.any((p) => p.id == id && p.from == me));
    await host.write('pz_pm', m.join(','));
    _prefsChanged();
  }

  Future<void> setFriendMuted(String id, bool muted) async {
    final f = friends[id];
    if (f == null) return;
    f.muted = muted;
    _changed();
  }

  Future<void> setNotifications(bool on) async {
    await host.write('pz_notif', on ? '1' : '0');
    _prefsChanged();
  }

  Map<String, dynamic> get _prefs => {'k': 'prefs', 'q': (!enabled || !notifications) ? pzAlertKinds.keys.toList() : quietKinds.toList(), 'pm': mutedPosts.toList()};

  /// People who could send me a note learn what I want to hear about, so the
  /// rest comes without any notification at all.
  void _prefsChanged() {
    _changed();
    for (final f in friends.values) {
      if (f.followsMe || f.followingThem) unawaited(_send(f.id, _prefs));
    }
  }

  /// Whether a note from [from] of [kind] should make a notification here.
  bool allowsAlert(String from, String kind, {String? postId}) {
    if (!enabled || !notifications) return false;
    if (quietKinds.contains(kind) || blocked.contains(from)) return false;
    if (friends[from]?.muted ?? false) return false;
    if (postId != null && mutedPosts.contains(postId)) return false;
    return true;
  }

  // ── Storage ───────────────────────────────────────────────────────────────

  Future<File> _dataFile() async => File('${(await host.dir()).path}/data.json');

  Future<String> mediaPath(String name) async {
    final d = await Directory('${(await host.dir()).path}/media').create(recursive: true);
    return '${d.path}/${_newId().substring(0, 8)}_$name';
  }

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    _loaded = true;
    try {
      await host.beforeLoad();
      final saved = await host.readKeys();
      if (saved != null && saved.isNotEmpty) keys = await PzKeys.fromJson(saved);
      final f = await _dataFile();
      if (await f.exists()) {
        final j = jsonDecode(await host.openStore(await f.readAsString())) as Map<String, dynamic>;
        if (j['v'] == 2) _restore(j);
      }
    } catch (e, st) {
      host.log(e, st);
    }
    // iPhone moves the app's folder on every update: point saved paths here.
    try {
      final media = '${(await host.dir()).path}/media';
      String fix(String p) {
        final i = p.lastIndexOf('/media/');
        return p.isEmpty || i < 0 ? p : '$media/${p.substring(i + 7)}';
      }
      for (final x in stories) {
        x.path = fix(x.path);
      }
      for (final x in items) {
        x.path = fix(x.path);
      }
      for (final x in posts) {
        x.media = [for (final m in x.media) fix(m)];
      }
    } catch (_) {}
    for (final f in friends.values) {
      client?.learnKey(f.id, f.key);
    }
    setPzAccent(accentIndex);
    notifyListeners();
    host.snapshotChanged();
  }

  void _restore(Map<String, dynamic> j) {
    for (final x in (j['f'] as List? ?? [])) {
      final f = PzFriend.from(x);
      if (f != null) friends[f.id] = f;
    }
    for (final x in (j['i'] as List? ?? [])) {
      final it = PzItem.from(x);
      if (it != null) items.add(it);
    }
    for (final x in (j['s'] as List? ?? [])) {
      final s = PzStory.parse(x);
      if (s != null) stories.add(s);
    }
    for (final x in (j['p'] as List? ?? [])) {
      final p = PzPost.parse(x);
      if (p != null) posts.add(p);
    }
    for (final e in ((j['mk'] as Map?) ?? {}).entries) {
      _myKeys[int.parse('${e.key}')] = base64Decode('${e.value}');
    }
    for (final o in ((j['tk'] as Map?) ?? {}).entries) {
      _theirKeys['${o.key}'] = {for (final e in (o.value as Map).entries) int.parse('${e.key}'): base64Decode('${e.value}')};
    }
    blocked = ((j['b'] as List?) ?? []).whereType<String>().toSet();
    contacts.addAll(((j['c'] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v')));
    _outbox.addAll([for (final o in (j['o'] as List? ?? [])) Map<String, dynamic>.from(o as Map)]);
  }

  Map<String, dynamic> _snapshot() => {
        'v': 2,
        'f': [for (final f in friends.values) f.toJson()],
        'i': [for (final i in items) i.toJson()],
        's': [for (final s in stories) s.toJson()],
        'p': [for (final p in posts) p.toJson()],
        'mk': _myKeys.map((k, v) => MapEntry('$k', base64Encode(v))),
        'tk': _theirKeys.map((o, m) => MapEntry(o, m.map((k, v) => MapEntry('$k', base64Encode(v))))),
        'b': blocked.toList(),
        'c': contacts,
        'o': _outbox,
      };

  Future<void> _writeNow() async {
    _save?.cancel();
    _save = null;
    _checkPush();
    if (!_loaded) return;
    try {
      final f = await _dataFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(await host.sealStore(jsonEncode(_snapshot())), flush: true);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  /// Writes what is pending at once (before the app goes, and in tests).
  Future<void> flush() => _writeNow();

  String _pushSig = '';
  void _changed() {
    if (_closed) return;
    notifyListeners();
    // Saving (and the notification snapshot) at most twice a second, not on
    // every change: a busy feed changes many times a second.
    _save ??= Timer(const Duration(milliseconds: 500), () => unawaited(_writeNow()));
  }

  void _checkPush() {
    if (_closed) return;
    final sig = jsonEncode(pushSnapshot());
    if (sig != _pushSig) {
      _pushSig = sig;
      host.snapshotChanged();
    }
  }

  /// What the iPhone notification extension needs to know about PeerZ.
  Map<String, dynamic> pushSnapshot() => {
        'on': enabled,
        'nt': notifications,
        if (keys != null) 'id': keys!.id,
        if (keys != null) 'priv': keys!.privateKey,
        'q': quietKinds.toList(),
        'm': [for (final f in friends.values) if (f.muted) f.id],
        'b': blocked.toList(),
        'pm': mutedPosts.toList(),
        'p': {for (final f in friends.values) if (f.key.isNotEmpty) f.id: {'pk': f.key, 'n': nameOf(f.id)}},
      };

  bool _closed = false;

  // ── Connecting ────────────────────────────────────────────────────────────

  /// Goes online if PeerZ is on and set up (or [force]d, during setup).
  Future<void> start({bool force = false}) async {
    await load();
    if (_closed || (!force && (!enabled || (!registered && keys == null)))) return;
    var k = keys;
    if (k == null) {
      k = await PzKeys.generate();
      await host.writeKeys(k.toJson());
      keys = k;
    }
    if (client == null || client!.url != host.serverUrl) {
      client?.close();
      final c = PzClient(url: host.serverUrl, keys: k, pushToken: host.pushToken, platform: host.platform);
      for (final f in friends.values) {
        c.learnKey(f.id, f.key);
      }
      c.onNote = _onNote;
      c.onReady = () {
        problem = c.serverHasPz ? '' : 'This server doesn\'t have PeerZ yet';
        notifyListeners();
        unawaited(refresh().then((_) => _flushOutbox()));
      };
      c.onDown = () {
        if (!_closed) notifyListeners();
      };
      client = c;
    }
    client!.pushToken = host.pushToken;
    client!.connect();
    _tick ??= Timer.periodic(const Duration(seconds: 90), (_) {
      if (host.foreground && online && registered) unawaited(refresh());
    });
    _sweep ??= Timer.periodic(const Duration(minutes: 5), (_) => sweep());
    unawaited(sweep());
  }

  int _busy = 0; // uploads under way

  /// The app went to the background: let the server know, so it pushes. An
  /// upload in progress keeps the line (opening the photo picker also counts
  /// as leaving the app for a moment).
  void suspend() {
    if (_busy == 0) stop();
  }

  void stop() {
    client?.close();
    client = null;
    _tick?.cancel();
    _sweep?.cancel();
    _tick = _sweep = null;
  }

  /// The app came to the front.
  Future<void> resumed() async {
    if (!enabled || !registered) return;
    await start();
    if (online) {
      client!.reconnect();
    }
  }

  Future<PzClient> _ready() async {
    await start(force: true);
    final c = client;
    if (c == null) throw const PzApiError(0, 'PeerZ is off');
    for (var i = 0; i < 120 && !c.connected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!c.connected) throw const PzApiError(0, 'Can\'t reach the server');
    if (!c.serverHasPz) throw const PzApiError(503, 'This server doesn\'t have PeerZ yet');
    return c;
  }

  // ── Setup and profile ─────────────────────────────────────────────────────

  Future<bool> usernameFree(String name) async {
    final r = await (await _ready()).get('/pz/check', {'u': name});
    return r['free'] == true;
  }

  /// Claims a username (the last step of setup). Returns an error, or null.
  Future<String?> register({required String username, required String name, required AvatarCfg avatar, String bio = '', bool find = true}) async {
    try {
      final c = await _ready();
      final r = await c.post('/pz/me', {'username': username.trim().toLowerCase(), 'name': name.trim(), 'bio': bio.trim(), 'avatar': avatar.toJson()});
      await host.write('pz_username', '${(r['me'] as Map)['username']}');
      await host.write('pz_name', name.trim());
      await host.write('pz_avatar', avatar.toJson());
      await host.write('pz_bio', bio.trim());
      await host.write('pz_find', find ? '1' : '0');
      await refresh();
      _changed();
      return null;
    } on PzApiError catch (e) {
      return e.message;
    }
  }

  Future<String?> setProfile({String? name, AvatarCfg? avatar, String? bio, String? username}) async {
    final newName = name?.trim() ?? myName;
    var newBio = bio?.trim() ?? myBio;
    if (newBio.length > 150) newBio = newBio.substring(0, 150);
    final newAvatar = avatar ?? myAvatar;
    try {
      final c = await _ready();
      final r = await c.post('/pz/me', {'name': newName, 'bio': newBio, 'avatar': newAvatar.toJson(), if (username != null) 'username': username.trim().toLowerCase()});
      await host.write('pz_username', '${(r['me'] as Map)['username']}');
      await host.write('pz_name', newName);
      await host.write('pz_bio', newBio);
      await host.write('pz_avatar', newAvatar.toJson());
      for (final f in friends.values) {
        if (f.followsMe) unawaited(_send(f.id, {'k': 'poke'}));
      }
      notifyListeners();
      return null;
    } on PzApiError catch (e) {
      return e.message;
    }
  }

  // ── Who is who ────────────────────────────────────────────────────────────

  bool isFriend(String id) => friends[id]?.friends ?? false;
  bool iFollow(String id) => friends[id]?.followingThem ?? false;
  List<PzFriend> get friendList => friends.values.where((f) => f.friends).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt));
  List<PzFriend> get followerList => friends.values.where((f) => f.followsMe).toList()..sort((a, b) => nameOf(a.id).compareTo(nameOf(b.id)));
  List<PzFriend> get followingList => friends.values.where((f) => f.followingThem).toList()..sort((a, b) => nameOf(a.id).compareTo(nameOf(b.id)));
  List<PzFriend> get requests => friends.values.where((f) => f.theirs == 'req').toList();
  List<PzFriend> get sentRequests => friends.values.where((f) => f.mine == 'req').toList();

  String nameOf(String id) {
    if (id == me) return myName;
    final f = friends[id];
    if (f != null && f.name.isNotEmpty) return f.name;
    if (f != null && f.username.isNotEmpty) return f.username;
    final c = contacts[id];
    return c != null ? host.contactName(c) : 'Someone';
  }

  PzFriend _person(String id) => friends.putIfAbsent(id, () => PzFriend(id, '', AvatarCfg.fromName(id)));

  PzFriend? _takeCard(dynamic card) {
    if (card is! Map || card['id'] is! String || card['id'] == me) return null;
    final f = _person(card['id'] as String)..takeCard(card);
    client?.learnKey(f.id, f.key);
    return f;
  }

  int unreadFrom(String id) {
    final f = friends[id];
    if (f == null) return 0;
    return items.where((i) => i.peer == id && !i.mine && (i.unopened || (i.kind != 'snap' && i.at > f.readAt))).length;
  }

  int get chatBadge => friendList.fold(0, (a, f) => a + unreadFrom(f.id));
  bool isNewStory(PzStory s) => s.ready && !s.seen && s.from != me && !s.expired && iFollow(s.from) && s.at >= (friends[s.from]?.since ?? 0);
  int get storyBadge => stories.where(isNewStory).length;
  int newStoriesFrom(String id) => stories.where((s) => s.from == id && isNewStory(s)).length;
  int _newPosts(bool blog) => posts.where((p) => p.blog == blog && p.from != me && !p.seen && p.ready && iFollow(p.from)).length + posts.where((p) => p.blog == blog && p.from == me).fold<int>(0, (a, p) => a + p.fresh);
  int get postBadge => _newPosts(false);
  int get blogBadge => _newPosts(true);
  int get unopened => enabled && registered ? chatBadge + storyBadge + postBadge + blogBadge + requests.length : 0;

  List<PzPost> postsOf(String id) => posts.where((p) => !p.blog && p.from == id && (p.ready || p.from == me)).toList()..sort((a, b) => b.at.compareTo(a.at));
  List<PzPost> _feedOf(bool blog) => posts.where((p) => p.blog == blog && p.ready && (p.from == me || iFollow(p.from))).toList()..sort((a, b) => b.at.compareTo(a.at));
  List<PzPost> get feed => _feedOf(false);
  List<PzPost> get blogFeed => _feedOf(true);
  /// How close I am to someone: chat, streaks, and likes and replies both ways.
  double affinity(String id) {
    if (id == me) return 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    var a = (friends[id]?.streak ?? 0) > 0 ? 3.0 : 0.0;
    a += items.where((i) => i.peer == id && now - i.at < 14 * 86400000).length.clamp(0, 40) / 10;
    for (final p in posts) {
      if (p.from == id && (p.likes.contains(me) || p.comments.any((c) => c.from == me))) a += 0.6;
      if (p.from == me && (p.likes.contains(id) || p.comments.any((c) => c.from == id))) a += 0.4;
    }
    return a.clamp(0.0, 10.0);
  }

  /// For You: posts and blogs, newest first ([latest]) or in the "Top"
  /// order worked out here on the phone (see rankTop).
  List<PzPost> forYou({int? nowMs, bool? latest}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final all = [for (final p in posts) if (p.ready && (p.from == me || iFollow(p.from))) p];
    final byId = {for (final p in all) p.id: p};
    final items = [
      for (final p in all)
        PzRankItem(id: p.id, from: p.from, at: p.at, kind: kindOf(p), seen: p.seen, mine: p.from == me, likes: p.likes.where((x) => x != me).length, comments: p.comments.where((c) => c.from != me).length),
    ];
    final ranked = (latest ?? feedLatest) ? rankLatest(items) : rankTop(items, now: now, closeness: affinity, signals: signals);
    return [for (final r in ranked) byId[r.id]!];
  }

  PzPost? post(String id) => posts.where((p) => p.id == id).firstOrNull;
  PzStory? story(String id) => stories.where((s) => s.id == id).firstOrNull;
  PzItem? item(String id) => items.where((x) => x.id == id).firstOrNull;
  List<PzItem> thread(String peer) => items.where((i) => i.peer == peer).toList()..sort((a, b) => a.at.compareTo(b.at));
  List<PzStory> storiesOf(String id) => stories.where((s) => s.from == id && !s.expired && s.ready).toList()..sort((a, b) => a.at.compareTo(b.at));

  // ── The server's picture ──────────────────────────────────────────────────

  Future<void>? _refreshing;
  bool _again = false;

  /// Brings everything up to date: who follows whom, and every story, post
  /// and blog I may see. This is also how anything missed catches up.
  Future<void> refresh() {
    final running = _refreshing;
    if (running != null) {
      _again = true;
      return running;
    }
    final run = _refreshOnce().whenComplete(() {
      _refreshing = null;
      if (_again && !_closed) {
        _again = false;
        unawaited(refresh());
      }
    });
    return _refreshing = run;
  }

  Future<void> _refreshOnce() async {
    final c = client;
    if (c == null || !c.connected || !c.serverHasPz) return;
    try {
      await _refreshMe(c);
      if (!registered) return;
      await _refreshFeed(c);
      problem = '';
    } on PzApiError catch (e) {
      problem = e.message;
    } catch (e, st) {
      host.log(e, st);
    }
    _changed();
  }

  Future<List<int>> _shared(String theirKey) async => (await CryptoService().deriveSharedSecret(keys!.pair, theirKey)).extractBytes();

  Future<void> _refreshMe(PzClient c) async {
    final r = await c.get('/pz/me');
    final mine = r['me'];
    if (mine == null) {
      // The server doesn't know me (deleted, or a different server): set up again.
      await host.write('pz_username', '');
      return;
    }
    await host.write('pz_username', '${(mine as Map)['username']}');
    final people = (r['people'] as Map?) ?? {};
    final related = <String>{...people.keys.map((k) => '$k')};
    for (final card in people.values) {
      final id = (card as Map)['id'] as String;
      final before = friends[id]?.mine ?? '';
      final f = _takeCard(card);
      if (f != null && f.followingThem && before != 'ok' && f.since == 0) f.since = DateTime.now().millisecondsSinceEpoch;
    }
    blocked = ((r['blocked'] as List?) ?? []).whereType<String>().toSet();
    for (final id in ((r['gone'] as List?) ?? []).whereType<String>()) {
      await _purge(id);
    }
    for (final f in friends.values) {
      if (!related.contains(f.id)) {
        f.mine = '';
        f.theirs = '';
      }
      if (!f.followingThem) f.since = 0;
    }
    // Keys: the ones people gave me, and my own copy.
    final bundles = (r['keys'] as Map?) ?? {};
    for (final e in bundles.entries) {
      final owner = '${e.key}';
      final theirKey = owner == me ? keys!.publicKey : friends[owner]?.key ?? '';
      if (theirKey.isEmpty) continue;
      final open = await pzOpenJson('${e.value}', await _shared(theirKey));
      if (open == null) continue;
      final got = {for (final k in open.entries) int.parse(k.key): base64Decode('${k.value}')};
      if (owner == me) {
        _myKeys.addAll(got);
      } else {
        _theirKeys[owner] = got;
      }
    }
    if (_myKeys.isEmpty) {
      _myKeys[1] = pzRandom(32);
      await _writeNow();
      await _giveKeys(const []);
    } else if (bundles[me] == null) {
      await _giveKeys(const []);
    }
    final need = ((r['needKeys'] as List?) ?? []).whereType<String>().toList();
    if (need.isNotEmpty) await _giveKeys(need);
  }

  /// Locks my content keys for each of [followers] (and always for myself, so
  /// a new phone can read what I put up) and leaves them on the server.
  Future<void> _giveKeys(List<String> followers) async {
    final c = client!;
    final plain = _myKeys.map((k, v) => MapEntry('$k', base64Encode(v)));
    final bundles = <String, String>{me: await pzSealJson(plain, await _shared(keys!.publicKey))};
    for (final id in followers) {
      final key = friends[id]?.key ?? '';
      if (key.isNotEmpty) bundles[id] = await pzSealJson(plain, await _shared(key));
    }
    await c.post('/pz/keys', {'bundles': bundles});
  }

  /// A new key for what I put up from now on, after someone stops being a follower.
  Future<void> _rotate() async {
    final next = _myKeys.keys.fold(0, (a, b) => a > b ? a : b) + 1;
    _myKeys[next] = pzRandom(32);
    await _writeNow();
    await _giveKeys([for (final f in followerList) f.id]);
  }

  int get _kv => _myKeys.keys.fold(0, (a, b) => a > b ? a : b);

  List<int>? _contentKey(String owner, int kv) => owner == me ? _myKeys[kv] : _theirKeys[owner]?[kv];

  // Things I changed a moment ago: an older answer from the server must not undo them.
  final _touched = <String, int>{};
  void _touch(String id) => _touched[id] = DateTime.now().millisecondsSinceEpoch;

  final _added = <String, int>{};

  Future<void> _refreshFeed(PzClient c) async {
    final began = DateTime.now().millisecondsSinceEpoch;
    final r = await c.get('/pz/feed');
    for (final card in ((r['people'] as Map?) ?? {}).values) {
      final id = (card as Map)['id'] as String;
      if (id == me) continue;
      final known = friends[id];
      final f = _takeCard(card);
      // Cards here don't say how we stand any better than /me does.
      if (known != null && f != null) client?.learnKey(f.id, f.key);
    }
    final here = <String>{};
    for (final raw in (r['items'] as List?) ?? []) {
      final it = raw as Map<String, dynamic>;
      final id = it['id'] as String, owner = it['owner'] as String, kind = it['kind'] as String;
      here.add(id);
      final key = _contentKey(owner, (it['kv'] as num).toInt());
      if (key == null) continue; // their key hasn't reached me yet
      final at = (it['at'] as num).toInt();
      final f = owner == me ? null : friends[owner];
      final old = owner != me && at < (f?.since ?? 0); // from before I followed
      if (kind == 'story') {
        await _takeStory(it, id, owner, at, key, old);
      } else {
        await _takePost(it, id, owner, kind == 'blog', at, key, old, began);
      }
    }
    bool gone(String id) => !here.contains(id) && (_added[id] ?? 0) < began;
    for (final p in posts.where((p) => gone(p.id)).toList()) {
      await _removePost(p);
    }
    for (final s in stories.where((s) => gone(s.id)).toList()) {
      await _removeStory(s);
    }
    unawaited(_fetchMissing());
  }

  Future<void> _takeStory(Map<String, dynamic> it, String id, String owner, int at, List<int> key, bool old) async {
    var s = story(id);
    if (s == null) {
      if (DateTime.now().millisecondsSinceEpoch - at > 24 * 3600 * 1000) return;
      final meta = await pzOpenJson('${it['meta']}', key);
      final blob = PzBlob.parse(((meta?['m'] as List?) ?? const []).firstOrNull);
      if (blob == null) return;
      s = PzStory(id: id, from: owner, path: '', at: at, blob: blob, seen: owner == me);
      stories.add(s);
    }
    final views = ((it['views'] as List?) ?? []).whereType<String>().toList();
    final reacts = ((it['reacts'] as Map?) ?? {}).map((k, v) => MapEntry('$k', '$v'));
    if (views.contains(me)) s.seen = true;
    if (s.from == me) {
      s.views
        ..clear()
        ..addAll(views);
      s.reacts
        ..clear()
        ..addAll(reacts);
    } else {
      s.myReact = reacts[me] ?? s.myReact;
    }
  }

  Future<void> _takePost(Map<String, dynamic> it, String id, String owner, bool blog, int at, List<int> key, bool old, int began) async {
    var p = post(id);
    final isNew = p == null;
    final meta = await pzOpenJson('${it['meta']}', key);
    if (meta == null) return;
    final blobs = ((meta['m'] as List?) ?? const []).map(PzBlob.parse).whereType<PzBlob>().toList();
    if (p == null) {
      p = PzPost(id: id, from: owner, at: at, media: List.filled(blobs.length, '', growable: true), blobs: blobs, blog: blog, seen: owner == me || old);
      posts.add(p);
    }
    if ((_touched['edit:$id'] ?? 0) < began) {
      p.caption = '${meta['c'] ?? ''}';
      p.place = '${meta['l'] ?? ''}';
      p.edited = it['edited'] == true;
      p.kv = (it['kv'] as num).toInt();
    }
    if ((_touched[id] ?? 0) >= began) return;
    final likes = ((it['likes'] as List?) ?? []).whereType<String>().toSet();
    final comments = <PzComment>[];
    final have = {for (final c in p.comments) c.id: c};
    for (final raw in (it['comments'] as List?) ?? []) {
      final cm = raw as Map<String, dynamic>;
      final cid = cm['id'] as String;
      var text = have[cid]?.text, name = have[cid]?.name;
      if (text == null) {
        final open = await pzOpenJson('${cm['data']}', key);
        text = '${open?['t'] ?? ''}'.trim();
        name = '${open?['n'] ?? ''}';
        if (text.isEmpty) continue;
      }
      comments.add(PzComment(id: cid, from: '${cm['by']}', name: name ?? '', text: text, at: (cm['at'] as num).toInt(), parent: '${cm['parent'] ?? ''}', likes: ((cm['likes'] as List?) ?? []).whereType<String>().toSet()));
    }
    if (owner == me && !isNew) {
      p.fresh += likes.where((x) => x != me && !p!.likes.contains(x)).length;
      p.fresh += comments.where((c) => c.from != me && !have.containsKey(c.id)).length;
    }
    p.likes
      ..clear()
      ..addAll(likes);
    p.comments
      ..clear()
      ..addAll(comments..sort((a, b) => a.at.compareTo(b.at)));
  }

  // ── Fetching files ────────────────────────────────────────────────────────

  bool _fetching = false;

  Future<bool> _fetch(PzBlob blob, String path) async {
    final c = client;
    if (c == null || !c.connected) return false;
    // Named after the file on the server, so a later try finds the half it has.
    final tmp = File('${(await Directory('${(await host.dir()).path}/media').create(recursive: true)).path}/dl_${blob.id}');
    try {
      if (!await tmp.exists()) {
        var last = 0.0;
        await c.download(blob.id, tmp, onProgress: (v) {
          if (v - last < 0.04 && v < 1) return;
          last = v;
          progress[blob.id] = v;
          if (!_closed) notifyListeners();
        });
      }
      await pzOpenFile(tmp.path, path, base64Decode(blob.key));
      await tmp.delete();
      progress.remove(blob.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Downloads whatever is still to come: stories first, then posts, then chat.
  bool _fetchAgain = false;

  Future<void> _fetchMissing() async {
    if (_fetching) {
      _fetchAgain = true; // more arrived while busy: go round once more
      return;
    }
    _fetching = true;
    try {
      for (final s in stories.where((s) => !s.ready && s.blob != null && !s.expired).toList()) {
        final path = await mediaPath('s_${s.id}.${s.blob!.ext}');
        if (await _fetch(s.blob!, path)) {
          s.path = path;
          _changed();
        }
      }
      for (final p in posts.toList()) {
        for (var k = 0; k < p.media.length && k < p.blobs.length; k++) {
          if (p.media[k].isNotEmpty) continue;
          final path = await mediaPath('p_${p.id}_$k.${p.blobs[k].ext}');
          if (await _fetch(p.blobs[k], path)) {
            p.media[k] = path;
            _changed();
          }
        }
      }
      for (final it in items.where((i) => i.blob != null && i.path.isEmpty && !i.mine && !(i.kind == 'snap' && i.openedAt > 0)).toList()) {
        final path = await mediaPath('c_${it.id}.${it.blob!.ext}');
        if (await _fetch(it.blob!, path)) {
          it.path = path;
          _changed();
        }
      }
    } finally {
      _fetching = false;
      if (_fetchAgain && !_closed) {
        _fetchAgain = false;
        unawaited(_fetchMissing());
      }
    }
  }

  // ── Notes between phones ──────────────────────────────────────────────────

  /// Sends a note; if it can't go now it waits and goes on the next connect.
  Future<bool> _send(String to, Map<String, dynamic> data, {bool quiet = true}) async {
    final c = client;
    if (c != null && await c.send(to, data, quiet: quiet, toKey: friends[to]?.key)) return true;
    if (data['k'] == 'poke' || data['k'] == 'prefs') return false; // stale by later
    _outbox.add({'to': to, 'd': data, 'q': quiet, 'at': DateTime.now().millisecondsSinceEpoch});
    if (_outbox.length > 200) _outbox.removeAt(0);
    _changed();
    return false;
  }

  Future<void> _flushOutbox() async {
    final c = client;
    if (c == null) return;
    for (final o in List.of(_outbox)) {
      final age = DateTime.now().millisecondsSinceEpoch - (o['at'] as num).toInt();
      if (age > 7 * 86400 * 1000) {
        _outbox.remove(o);
        continue;
      }
      final data = Map<String, dynamic>.from(o['d'] as Map);
      final to = '${o['to']}';
      if (!await c.send(to, data, quiet: o['q'] != false, toKey: friends[to]?.key)) break;
      _outbox.remove(o);
      final it = item('${data['i']}');
      if (it != null && it.mine) it.state = '';
    }
    _changed();
  }

  /// The one small note that makes a notification (or, if they muted this
  /// kind, only tells their app to look).
  Future<void> _alert(String to, String type, String id, {String text = '', String? postId}) async {
    final f = friends[to];
    final kind = pzAlertKindOf(type);
    var quiet = false;
    if (f != null && ((kind != null && f.quiet.contains(kind)) || (postId != null && f.mutedPosts.contains(postId)))) quiet = true;
    await _send(to, {'k': 'al', 't': type, 'i': id, if (text.isNotEmpty) 'x': text.length > 100 ? '${text.substring(0, 100)}...' : text, 'n': myName}, quiet: quiet);
  }

  static String alertText(String type, String name, String x) => switch (type) {
        'snap' => '$name sent you a Pzzz',
        'msg' => x.isEmpty ? '$name sent you a chat' : '$name: $x',
        'media' => '$name sent ${x.isEmpty ? 'a file' : x}',
        'story' => '$name added to their story',
        'react' => '$name reacted $x to your story',
        'post' => '$name shared a new post',
        'blog' => x.isEmpty ? '$name wrote a new blog' : '$name wrote a blog: $x',
        'like' => '$name liked your post',
        'comment' => '$name commented: $x',
        'reply' => '$name replied: $x',
        'fr' => '$name sent you a friend request',
        'ok' => '$name accepted your friend request',
        'px' => '$name wants to add you on PeerX',
        _ => '$name on PeerZ',
      };

  void _pokeSoon() {
    _poke?.cancel();
    _poke = Timer(const Duration(milliseconds: 400), () => unawaited(refresh()));
  }

  Future<void> _onNote(PzNote n) async {
    final from = n.from, j = n.data;
    final k = j['k'];
    if (blocked.contains(from)) return;
    try {
      if (k == 'al') {
        final type = '${j['t']}', name = '${j['n'] ?? ''}';
        final f = _person(from);
        if (f.name.isEmpty) f.name = name.length > 24 ? name.substring(0, 24) : name;
        if (type == 'react') {
          final e = '${j['x'] ?? ''}';
          if (f.friends && e.isNotEmpty && e.length <= 8) {
            items.removeWhere((x) => x.kind == 'react' && x.peer == from && !x.mine && x.ref == j['i']);
            items.add(PzItem(id: _newId(), peer: from, mine: false, kind: 'react', text: e, ref: '${j['i']}', at: DateTime.now().millisecondsSinceEpoch));
            f.lastAt = DateTime.now().millisecondsSinceEpoch;
          }
        }
        _pokeSoon();
        final allowed = enabled && allowsAlert(from, pzAlertKindOf(type) ?? type, postId: type == 'like' || type == 'comment' ? '${j['i']}' : null);
        if (!host.foreground && allowed) {
          await host.notify(from, alertText(type, nameOf(from), '${j['x'] ?? ''}'), PzTarget(type, '${j['i']}', from));
        } else if (host.foreground && allowed && (type == 'msg' || type == 'media' || type == 'snap')) {
          host.banner(from, nameOf(from), alertText(type, nameOf(from), '${j['x'] ?? ''}'), PzTarget(type, '${j['i']}', from));
        }
        _changed();
        return;
      }
      if (k == 'poke') {
        _pokeSoon();
        return;
      }
      if (k == 'pxask' || k == 'pxid' || k == 'pxme' || k == 'pxno') {
        await _onPx(from, '$k', j);
        return;
      }
      if (k == 'prefs') {
        final f = _person(from);
        f.quiet = ((j['q'] as List?) ?? const []).whereType<String>().toSet();
        f.mutedPosts = ((j['pm'] as List?) ?? const []).whereType<String>().toSet();
        _changed();
        return;
      }
      // Everything below is chat: only between people who follow each other.
      var f = friends[from];
      if (f == null || !f.friends) {
        await refresh(); // they may have only just been approved
        f = friends[from];
        if (f == null || !f.friends) return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = '${j['i'] ?? ''}';
      var at = (j['at'] as num?)?.toInt() ?? now;
      if (at > now || now - at > 7 * 86400 * 1000) at = now;
      switch (k) {
        case 'msg':
          final t = '${j['t'] ?? ''}'.trim();
          if (id.isEmpty || id.length > 40 || t.isEmpty || t.length > 4000 || item(id) != null) return;
          items.add(PzItem(id: id, peer: from, mine: false, kind: 'msg', text: t, ref: '${j['sr'] ?? ''}', reply: '${j['r'] ?? ''}', at: at));
          f.lastAt = now;
          typingUntil.remove(from);
        case 'media':
          final blob = PzBlob.parse(j['bl']);
          final mk = '${j['mk']}';
          if (blob == null || id.isEmpty || id.length > 40 || item(id) != null || !const {'photo', 'video', 'file', 'voice'}.contains(mk)) return;
          var name = '${j['nm'] ?? ''}'.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
          if (name.length > 100) name = name.substring(name.length - 100);
          items.add(PzItem(id: id, peer: from, mine: false, kind: mk, reply: '${j['r'] ?? ''}', at: at)
            ..blob = blob
            ..fileName = name
            ..size = (j['sz'] as num?)?.toInt() ?? 0
            ..dur = (j['d'] as num?)?.toInt() ?? 0);
          f.lastAt = now;
          typingUntil.remove(from);
          unawaited(_fetchMissing());
        case 'snap':
          final blob = PzBlob.parse(j['bl']);
          if (blob == null || id.isEmpty || id.length > 40 || item(id) != null) return;
          final mode = ((j['m'] as num?)?.toInt() ?? snapOnce).clamp(snapOnce, snapKeep);
          items.add(PzItem(id: id, peer: from, mine: false, kind: 'snap', mode: mode, secs: ((j['s'] as num?)?.toInt() ?? 5).clamp(1, 30), canSave: j['sv'] == true, shots: j['sh'] == true, at: at)..blob = blob);
          _streak(f, mine: false, theirN: (j['n'] as num?)?.toInt());
          unawaited(_fetchMissing());
        case 'rx':
          final it = item(id);
          final e = '${j['e'] ?? ''}';
          if (it == null || it.peer != from || e.length > 8) return;
          e.isEmpty ? it.reacts.remove(from) : it.reacts[from] = e;
        case 'edit':
          final it = item(id);
          final t = '${j['t'] ?? ''}'.trim();
          if (it == null || it.peer != from || it.mine || it.kind != 'msg' || t.isEmpty || t.length > 4000) return;
          it.text = t;
          it.edited = true;
        case 'del':
          final it = item(id);
          if (it == null || it.peer != from || it.mine) return;
          await _dropFile(it);
          items.remove(it);
        case 'seen':
          final upTo = (j['u'] as num?)?.toInt() ?? 0;
          if (upTo <= f.theirRead) return;
          f.theirRead = upTo > now ? now : upTo;
        case 'typing':
          typingUntil[from] = now + 5000;
          notifyListeners();
          Timer(const Duration(milliseconds: 5200), () {
            if (!_closed) notifyListeners();
          });
          return;
        case 'open':
          final it = item(id);
          if (it == null || !it.mine || it.peer != from) return;
          it.openedAt = now;
          if (it.mode != snapKeep) await _dropFile(it);
        case 'saved':
          final it = item(id);
          if (it == null || !it.mine || it.peer != from) return;
          it.saved = true;
        case 'shot':
          final it = item(id);
          if (it == null || !it.mine || it.peer != from) return;
          it.shot = true;
        default:
          return;
      }
      _changed();
      await _writeNow(); // on disk before the server lets go of it
    } catch (e, st) {
      host.log(e, st);
    }
  }

  // ── Following ─────────────────────────────────────────────────────────────

  /// Runs a follow action and brings the picture up to date. Returns an error.
  Future<String?> _act(String action, String id, {String why = ''}) async {
    try {
      final c = await _ready();
      final r = await c.post('/pz/act', {'a': action, 'id': id, if (why.isNotEmpty) 'why': why});
      _takeCard(r['person']);
      return null;
    } on PzApiError catch (e) {
      return e.message;
    }
  }

  // PeerZ is friends: one asks, the other accepts. (The server's words for it
  // are still "follow" and "approve".)

  /// Asks [id] to be friends; if they had already asked me, that accepts.
  Future<String?> follow(String id, {bool tell = true}) async {
    final err = await _act('follow', id);
    if (err == null) {
      if (friends[id]?.mine == 'req') {
        unawaited(_send(id, _prefs));
        if (tell) await _alert(id, 'fr', me);
      } else if (isFriend(id)) {
        try {
          await _giveKeys([id]);
        } catch (_) {}
        unawaited(_send(id, _prefs));
        await _alert(id, 'ok', me);
      }
    }
    _changed();
    return err;
  }

  /// Takes back a request, or ends a friendship for both.
  Future<String?> unfollow(String id) async {
    final were = isFriend(id);
    final err = await _act('unfollow', id);
    if (err == null) {
      _theirKeys.remove(id);
      for (final p in posts.where((p) => p.from == id).toList()) {
        await _removePost(p);
      }
      for (final s in stories.where((s) => s.from == id).toList()) {
        await _removeStory(s);
      }
      if (were) {
        try {
          await _rotate(); // a new key for what I put up from now on
        } catch (_) {}
      }
      unawaited(_send(id, {'k': 'poke'}));
    }
    _changed();
    return err;
  }

  Future<String?> approve(String id) async {
    final err = await _act('approve', id);
    if (err == null) {
      try {
        await _giveKeys([id]);
      } catch (_) {} // the next refresh sees they still need them
      unawaited(_send(id, _prefs));
      await _alert(id, 'ok', me);
    }
    _changed();
    return err;
  }

  Future<String?> decline(String id) async {
    final err = await _act('decline', id);
    if (err == null) unawaited(_send(id, {'k': 'poke'}));
    _changed();
    return err;
  }

  Future<String?> removeFriend(String id) => unfollow(id);

  /// Someone deleted their account: nothing of theirs stays on this phone.
  Future<void> _purge(String id) async {
    if (!friends.containsKey(id) && !contacts.containsKey(id) && !items.any((i) => i.peer == id)) return;
    await deleteThread(id);
    for (final p in posts.where((p) => p.from == id).toList()) {
      await _removePost(p);
    }
    for (final s in stories.where((s) => s.from == id).toList()) {
      await _removeStory(s);
    }
    friends.remove(id);
    contacts.remove(id);
    _theirKeys.remove(id);
    typingUntil.remove(id);
    _outbox.removeWhere((o) => o['to'] == id);
    await _setPx([...pxWants]..remove(id));
    _changed();
  }

  // ── Adding a PeerZ friend on PeerX ──
  // The two IDs are never put together anywhere but on the two phones: the
  // PeerX one travels inside an encrypted PeerZ note, and only once allowed.

  /// Friends asking to add me on PeerX, waiting for my answer.
  List<String> get pxWants => host.read('pz_pxin').split(',').where((e) => e.isNotEmpty).toList();
  Future<void> _setPx(List<String> ids) => host.write('pz_pxin', ids.join(','));
  bool _within(String key, Duration d) => DateTime.now().millisecondsSinceEpoch - (int.tryParse(host.read(key)) ?? 0) < d.inMilliseconds;
  Future<void> _stamp(String key) => host.write(key, '${DateTime.now().millisecondsSinceEpoch}');

  /// Whether my ask to [id] is still waiting (it can be repeated after a day).
  bool pxAsked(String id) => _within('pz_pxout_$id', const Duration(days: 1));

  /// They said no to my ask: I can ask again a day later.
  bool pxRefused(String id) => _within('pz_pxrefused_$id', const Duration(days: 1));

  Future<String?> pxAsk(String id) async {
    if (!isFriend(id)) return 'You need to be friends';
    if (pxRefused(id)) return '${nameOf(id)} said no. You can ask again tomorrow.';
    if (pxAsked(id)) return 'You already asked';
    await _stamp('pz_pxout_$id');
    await _send(id, {'k': 'pxask'});
    await _alert(id, 'px', me);
    notifyListeners();
    return null;
  }

  Future<void> pxAllow(String id) async {
    if (!pxWants.contains(id) || host.peerxId.isEmpty) return;
    await _stamp('pz_pxok_$id');
    await _setPx([...pxWants]..remove(id));
    await _send(id, {'k': 'pxid', 'x': host.peerxId});
    notifyListeners();
  }

  Future<void> pxDeny(String id) async {
    await _stamp('pz_pxno_$id');
    await _setPx([...pxWants]..remove(id));
    await _send(id, {'k': 'pxno'});
    notifyListeners();
  }

  static final _peerxShape = RegExp(r'^[0-9a-f]{32}$');

  Future<void> _onPx(String from, String k, Map<String, dynamic> j) async {
    var f = friends[from];
    if (f == null || !f.friends) {
      await refresh();
      f = friends[from];
      if (f == null || !f.friends) return;
    }
    final theirs = '${j['x'] ?? ''}';
    switch (k) {
      case 'pxask':
        // Having said no, don't be asked again for a day.
        if (_within('pz_pxno_$from', const Duration(days: 1)) || pxWants.contains(from)) return;
        await _setPx([...pxWants, from]);
      case 'pxid':
        // Only from someone I actually asked.
        if (!_within('pz_pxout_$from', const Duration(days: 7)) || !_peerxShape.hasMatch(theirs)) return;
        await host.write('pz_pxout_$from', '');
        contacts.removeWhere((_, v) => v == theirs);
        contacts[from] = theirs;
        await _send(from, {'k': 'pxme', 'x': host.peerxId});
        await host.addOnPeerx(theirs);
      case 'pxme':
        // Only from someone I said yes to.
        if (!_within('pz_pxok_$from', const Duration(days: 7)) || !_peerxShape.hasMatch(theirs)) return;
        await host.write('pz_pxok_$from', '');
        contacts.removeWhere((_, v) => v == theirs);
        contacts[from] = theirs;
        await host.expectFromPeerx(theirs);
      case 'pxno':
        // Only an answer to an ask of mine.
        if (!_within('pz_pxout_$from', const Duration(days: 7))) return;
        await host.write('pz_pxout_$from', '');
        await _stamp('pz_pxrefused_$from');
    }
    _changed();
  }

  Future<String?> block(String id) async {
    final err = await _act('block', id);
    if (err == null) {
      blocked.add(id);
      _theirKeys.remove(id);
      for (final p in posts.where((p) => p.from == id).toList()) {
        await _removePost(p);
      }
      for (final s in stories.where((s) => s.from == id).toList()) {
        await _removeStory(s);
      }
      await deleteThread(id);
      try {
        await _rotate();
      } catch (_) {}
      unawaited(refresh());
    }
    _changed();
    return err;
  }

  Future<String?> unblock(String id) async {
    final err = await _act('unblock', id);
    if (err == null) blocked.remove(id);
    _changed();
    return err;
  }


  List<PzFriend> _cards(dynamic list) {
    final out = <PzFriend>[];
    for (final card in (list as List?) ?? []) {
      final f = _takeCard(card);
      if (f == null) continue;
      f.via = (((card as Map)['via'] as List?) ?? const []).whereType<String>().toList();
      out.add(f);
    }
    return out;
  }

  Future<List<PzFriend>> search(String q) async => (await everyone(q)).people;

  /// Everyone on PeerZ whose name matches [q] (all of them for ''), fifty at
  /// a time from [offset].
  Future<({List<PzFriend> people, bool more})> everyone(String q, [int offset = 0]) async {
    final r = await (await _ready()).get('/pz/search', {'q': q, 'o': '$offset'});
    final out = _cards(r['people']);
    host.snapshotChanged();
    notifyListeners();
    return (people: out, more: r['more'] == true);
  }

  /// People to suggest: PeerX contacts who said they're here, then people
  /// followed by people I follow.
  Future<List<PzFriend>> suggestions() async {
    final c = await _ready();
    final out = <PzFriend>[];
    for (final id in contacts.keys.toList()) {
      final have = friends[id];
      if (have != null && (have.mine.isNotEmpty || blocked.contains(id))) continue;
      try {
        final r = await c.get('/pz/user', {'id': id});
        final f = _takeCard(r['person']);
        if (f != null && f.mine.isEmpty) out.add(f);
      } on PzApiError catch (e) {
        if (e.status == 404) contacts.remove(id);
      }
    }
    try {
      final r = await c.get('/pz/suggest');
      out.addAll(_cards(r['people']).where((f) => !out.any((o) => o.id == f.id)));
    } on PzApiError catch (_) {}
    return out;
  }

  /// Someone's page: their card, and who follows whom if I may see it.
  Future<({List<String> followers, List<String> following})?> userPage(String id) async {
    try {
      final r = await (await _ready()).get('/pz/user', {'id': id});
      _takeCard(r['person']);
      for (final card in ((r['people'] as Map?) ?? {}).values) {
        final pid = (card as Map)['id'] as String;
        if (pid != me) _takeCard(card);
      }
      notifyListeners();
      if (r['followers'] == null) return null;
      return (followers: (r['followers'] as List).whereType<String>().toList(), following: (r['following'] as List).whereType<String>().toList());
    } on PzApiError {
      return null;
    }
  }

  // ── Putting things up ─────────────────────────────────────────────────────

  Future<PzBlob> _upload(File source, String ext, {List<String>? to, int days = 7, void Function(double)? onProgress}) async {
    final c = await _ready();
    final key = pzRandom(32);
    final sealed = await mediaPath('up.enc');
    _busy++;
    try {
      await pzSealFile(source.path, sealed, key);
      final id = await c.upload(File(sealed), to: to, days: days, onProgress: onProgress);
      return PzBlob(id, base64Encode(key), ext);
    } finally {
      _busy--;
      try {
        await File(sealed).delete();
      } catch (_) {}
    }
  }

  String _errorOf(Object e) => e is PzApiError ? e.message : '$e'.replaceFirst('Exception: ', '');

  Future<String?> _publish(String kind, List<File> files, {String caption = '', String place = '', void Function(double)? onProgress}) async {
    final made = <String>[];
    try {
      final c = await _ready();
      if (_myKeys.isEmpty) await refresh();
      if (_myKeys.isEmpty) return 'Not ready yet. Try again';
      final id = _newId();
      final blobs = <PzBlob>[];
      for (var k = 0; k < files.length; k++) {
        final ready = await host.prepare(files[k]);
        final keep = await mediaPath('${kind[0]}_${id}_$k.${ready.ext}');
        await ready.file.copy(keep);
        made.add(keep);
        final up = await _upload(File(keep), ready.ext, onProgress: (v) => onProgress?.call((k + v) / files.length));
        final small = await host.thumbnail(File(keep), ready.ext == 'mp4' || ready.ext == 'mov');
        blobs.add(small == null || small.length > 1100 ? up : PzBlob(up.id, up.key, up.ext, base64Encode(small)));
      }
      final kv = _kv;
      final meta = await pzSealJson({'m': [for (final b in blobs) b.toJson()], if (caption.isNotEmpty) 'c': caption, if (place.isNotEmpty) 'l': place}, _myKeys[kv]!);
      final r = await c.post('/pz/item', {'id': id, 'kind': kind, 'kv': kv, 'meta': meta, 'blobs': [for (final b in blobs) b.id]});
      final at = (r['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch;
      _added[id] = DateTime.now().millisecondsSinceEpoch;
      if (kind == 'story') {
        stories.add(PzStory(id: id, from: me, path: made.first, at: at, blob: blobs.first, seen: true));
      } else {
        posts.add(PzPost(id: id, from: me, caption: caption, place: place, at: at, media: List.of(made), blobs: blobs, blog: kind == 'blog', seen: true)..kv = kv);
      }
      _changed();
      for (final f in followerList) {
        unawaited(_alert(f.id, kind, id, text: kind == 'blog' ? caption : ''));
      }
      onProgress?.call(1);
      return null;
    } catch (e, st) {
      host.log(e, st);
      for (final m in made) {
        try {
          await File(m).delete();
        } catch (_) {}
      }
      return _errorOf(e);
    }
  }

  Future<String?> postStory(File file, {void Function(double)? onProgress}) => _publish('story', [file], onProgress: onProgress);

  static String _clip(String t, int n) {
    final x = t.trim();
    return x.length > n ? x.substring(0, n) : x;
  }

  Future<String?> createPost(List<File> files, {String caption = '', String place = '', bool blog = false, void Function(double)? onProgress}) async {
    if (blog) {
      if (caption.trim().isEmpty && files.isEmpty) return 'Write something first';
    } else if (files.isEmpty) {
      return 'Pick at least one photo or video';
    }
    return _publish(blog ? 'blog' : 'post', files.take(blog ? 4 : 10).toList(), caption: _clip(caption, blog ? 500 : 2200), place: blog ? '' : _clip(place, 80), onProgress: onProgress);
  }

  void _pokeFollowers() {
    for (final f in followerList) {
      unawaited(_send(f.id, {'k': 'poke'}));
    }
  }

  Future<String?> editPost(PzPost p, {required String caption, required String place}) async {
    if (p.from != me) return 'Not yours';
    try {
      final c = await _ready();
      final kv = _kv;
      final cap = _clip(caption, p.blog ? 500 : 2200), where = p.blog ? '' : _clip(place, 80);
      _touch('edit:${p.id}');
      final meta = await pzSealJson({'m': [for (final b in p.blobs) b.toJson()], if (cap.isNotEmpty) 'c': cap, if (where.isNotEmpty) 'l': where}, _myKeys[kv]!);
      // The comments stay locked with the key the post had, so it keeps it.
      final use = _myKeys.containsKey(p.kv) ? p.kv : kv;
      final sealed = use == kv ? meta : await pzSealJson({'m': [for (final b in p.blobs) b.toJson()], if (cap.isNotEmpty) 'c': cap, if (where.isNotEmpty) 'l': where}, _myKeys[use]!);
      await c.post('/pz/item', {'id': p.id, 'kind': p.blog ? 'blog' : 'post', 'kv': use, 'meta': sealed});
      p.caption = cap;
      p.place = where;
      p.edited = true;
      _changed();
      _pokeFollowers();
      return null;
    } on PzApiError catch (e) {
      return e.message;
    }
  }

  Future<String?> _takeDown(String id) async {
    try {
      await (await _ready()).post('/pz/item/delete', {'id': id});
      return null;
    } on PzApiError catch (e) {
      return e.message;
    }
  }

  Future<String?> deletePost(PzPost p) async {
    if (p.from != me) return 'Not yours';
    final err = await _takeDown(p.id);
    if (err != null) return err;
    await _removePost(p);
    if (mutedPosts.contains(p.id)) await setPostMuted(p.id, false);
    _pokeFollowers();
    return null;
  }

  Future<String?> deleteStory(PzStory s) async {
    if (s.from != me) return 'Not yours';
    final err = await _takeDown(s.id);
    if (err != null) return err;
    await _removeStory(s);
    _pokeFollowers();
    return null;
  }

  Future<void> _removePost(PzPost p) async {
    for (final m in p.media) {
      if (m.isEmpty) continue;
      try {
        await File(m).delete();
      } catch (_) {}
    }
    posts.remove(p);
    _changed();
  }

  Future<void> _removeStory(PzStory s) async {
    if (s.path.isNotEmpty) {
      try {
        await File(s.path).delete();
      } catch (_) {}
    }
    stories.remove(s);
    _changed();
  }

  // ── Likes, comments, views ────────────────────────────────────────────────

  Future<String?> _op(PzPost? p, Map<String, dynamic> op) async {
    try {
      await (await _ready()).post('/pz/op', op);
      return null;
    } on PzApiError catch (e) {
      if (p != null) _touched.remove(p.id);
      _pokeSoon(); // put back what the server really has
      return e.message;
    }
  }

  Future<String?> toggleLike(PzPost p) async {
    final on = !p.likes.contains(me);
    on ? p.likes.add(me) : p.likes.remove(me);
    _touch(p.id);
    _changed();
    if (on && p.from != me) {
      signals.liked(p.from, kindOf(p), DateTime.now().millisecondsSinceEpoch);
      _sigChanged();
    }
    final err = await _op(p, {'item': p.id, 'op': on ? 'like' : 'unlike'});
    if (err == null && on && p.from != me) await _alert(p.from, 'like', p.id, postId: p.id);
    return err;
  }

  Future<String?> addComment(PzPost p, String text, {String parent = ''}) async {
    final t = _clip(text, 500);
    if (t.isEmpty) return null;
    final key = _contentKey(p.from, p.kv);
    if (key == null) return 'Not ready yet. Try again';
    final par = parent.isEmpty ? null : p.comments.where((x) => x.id == parent).firstOrNull;
    final c = PzComment(id: _newId(), from: me, name: myName, text: t, at: DateTime.now().millisecondsSinceEpoch, parent: par?.id ?? '');
    if (p.from != me) {
      signals.commented(p.from, kindOf(p), DateTime.now().millisecondsSinceEpoch);
      _sigChanged();
    }
    p.comments.add(c);
    _touch(p.id);
    _changed();
    final err = await _op(p, {'item': p.id, 'op': 'comment', 'cid': c.id, 'parent': c.parent, 'data': await pzSealJson({'t': c.text, 'n': c.name}, key)});
    if (err != null) {
      p.comments.remove(c);
      _changed();
      return err;
    }
    if (p.from != me) await _alert(p.from, 'comment', p.id, text: t, postId: p.id);
    if (par != null && par.from != me && par.from != p.from) await _alert(par.from, 'reply', p.id, text: t);
    return null;
  }

  Future<String?> toggleCommentLike(PzPost p, PzComment c) async {
    final on = !c.likes.contains(me);
    on ? c.likes.add(me) : c.likes.remove(me);
    _touch(p.id);
    _changed();
    return _op(p, {'item': p.id, 'op': on ? 'clike' : 'cunlike', 'cid': c.id});
  }

  bool canDeleteComment(PzPost p, PzComment c) => c.from == me || p.from == me;

  Future<String?> deleteComment(PzPost p, PzComment c) async {
    if (!canDeleteComment(p, c)) return 'Not yours';
    final ids = <String>{c.id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final x in p.comments) {
        if (x.parent.isNotEmpty && ids.contains(x.parent) && ids.add(x.id)) grew = true;
      }
    }
    p.comments.removeWhere((x) => ids.contains(x.id));
    _touch(p.id);
    _changed();
    return _op(p, {'item': p.id, 'op': 'uncomment', 'cid': c.id});
  }

  void markPostSeen(PzPost p) {
    if (p.seen && p.fresh == 0) return;
    p.seen = true;
    p.fresh = 0;
    _changed();
  }

  void markAllPostsSeen({bool blogs = false}) {
    var any = false;
    for (final p in posts) {
      if (p.blog != blogs || (p.seen && p.fresh == 0) || (!p.ready && p.from != me)) continue;
      p.seen = true;
      p.fresh = 0;
      any = true;
    }
    if (any) _changed();
  }

  Future<void> viewedStory(PzStory s) async {
    if (s.seen) return;
    s.seen = true;
    if (s.from != me) {
      signals.storyWatched(s.from, DateTime.now().millisecondsSinceEpoch);
      _sigChanged();
    }
    _changed();
    await _op(null, {'item': s.id, 'op': 'view'});
  }

  /// Reacts to a story ('' takes it back). It shows in our chat too.
  Future<String?> reactToStory(PzStory s, String emoji) async {
    if (s.from == me) return null;
    s.myReact = emoji;
    items.removeWhere((x) => x.kind == 'react' && x.mine && x.peer == s.from && x.ref == s.id);
    if (emoji.isNotEmpty && isFriend(s.from)) {
      items.add(PzItem(id: _newId(), peer: s.from, mine: true, kind: 'react', text: emoji, ref: s.id, at: DateTime.now().millisecondsSinceEpoch));
    }
    _changed();
    final err = await _op(null, {'item': s.id, 'op': 'react', 'emoji': emoji});
    if (err == null && emoji.isNotEmpty) await _alert(s.from, 'react', s.id, text: emoji);
    return err;
  }

  // ── Chat ──────────────────────────────────────────────────────────────────

  Future<void> sendMessage(String peer, String text, {String storyRef = '', String replyTo = ''}) async {
    final t = _clip(text, 4000);
    final f = friends[peer];
    if (t.isEmpty || f == null || !f.friends) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final it = PzItem(id: _newId(), peer: peer, mine: true, kind: 'msg', text: t, ref: storyRef, reply: replyTo, at: now)..state = 'wait';
    items.add(it);
    f.lastAt = now;
    f.readAt = now;
    _changed();
    if (await _send(peer, {'k': 'msg', 'i': it.id, 't': t, 'at': now, if (storyRef.isNotEmpty) 'sr': storyRef, if (replyTo.isNotEmpty) 'r': replyTo})) it.state = '';
    _changed();
    await _alert(peer, 'msg', it.id, text: t);
  }

  Future<void> replyToStory(PzStory s, String text) => sendMessage(s.from, text, storyRef: s.id);

  /// A photo, video, file or voice note that stays in the chat.
  Future<String?> sendMedia(String peer, File source, String kind, {String name = '', int dur = 0, String replyTo = '', void Function(double)? onProgress}) async {
    final f = friends[peer];
    if (f == null || !f.friends) return 'You need to be friends';
    final now = DateTime.now().millisecondsSinceEpoch;
    PzItem? it;
    try {
      await _ready();
      var ext = source.path.contains('.') ? source.path.split('.').last.toLowerCase() : 'bin';
      var file = source;
      var duration = dur;
      if (kind == 'photo' || kind == 'video') {
        final ready = await host.prepare(source);
        file = ready.file;
        ext = ready.ext;
        if (ready.durationMs > 0) duration = ready.durationMs;
      }
      if (!RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext)) ext = 'bin';
      final id = _newId();
      final keep = await mediaPath('c_$id.$ext');
      await file.copy(keep);
      it = PzItem(id: id, peer: peer, mine: true, kind: kind, path: keep, reply: replyTo, at: now)
        ..fileName = name
        ..size = await File(keep).length()
        ..dur = duration
        ..state = 'wait';
      items.add(it);
      f.lastAt = now;
      f.readAt = now;
      _changed();
      final blob = await _upload(File(keep), ext, to: [peer], days: 30, onProgress: onProgress);
      it.blob = blob;
      final note = {'k': 'media', 'i': id, 'mk': kind, 'at': now, 'bl': blob.toJson(), 'nm': name, 'sz': it.size, 'd': duration, if (replyTo.isNotEmpty) 'r': replyTo};
      if (await _send(peer, note)) it.state = '';
      _changed();
      await _alert(peer, 'media', id, text: switch (kind) { 'photo' => 'a photo', 'video' => 'a video', 'voice' => 'a voice note', _ => 'a file' });
      return null;
    } catch (e, st) {
      host.log(e, st);
      if (it != null) {
        it.state = 'fail';
        _changed();
      }
      return _errorOf(e);
    }
  }

  Future<void> react(PzItem it, String emoji) async {
    final next = it.reacts[me] == emoji ? '' : emoji;
    next.isEmpty ? it.reacts.remove(me) : it.reacts[me] = next;
    _changed();
    await _send(it.peer, {'k': 'rx', 'i': it.id, 'e': next});
    if (next.isNotEmpty && !it.mine) await _alert(it.peer, 'msg', it.id, text: 'reacted $next to your message');
  }

  Future<void> editMessage(PzItem it, String text) async {
    final t = _clip(text, 4000);
    if (!it.mine || it.kind != 'msg' || t.isEmpty || t == it.text) return;
    it.text = t;
    it.edited = true;
    _changed();
    await _send(it.peer, {'k': 'edit', 'i': it.id, 't': t});
  }

  Future<void> deleteMessage(PzItem it, {bool forEveryone = false}) async {
    await _dropFile(it);
    items.remove(it);
    _outbox.removeWhere((o) => (o['d'] as Map)['i'] == it.id);
    _changed();
    if (forEveryone && it.mine) await _send(it.peer, {'k': 'del', 'i': it.id});
  }

  void markChatRead(String id) {
    final f = friends[id];
    if (f == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final newest = items.where((i) => i.peer == id && !i.mine && i.kind != 'snap').fold<int>(0, (a, i) => i.at > a ? i.at : a);
    final tell = newest > f.seenTold && f.friends;
    if (f.readAt >= now - 500 && !tell && unreadFrom(id) == 0) return;
    f.readAt = now;
    if (tell) {
      f.seenTold = newest;
      unawaited(client?.send(id, {'k': 'seen', 'u': now}, toKey: f.key) ?? Future.value(false));
    }
    _changed();
  }

  bool isTyping(String id) => (typingUntil[id] ?? 0) > DateTime.now().millisecondsSinceEpoch;

  final _typedAt = <String, int>{};
  void typing(String peer) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - (_typedAt[peer] ?? 0) < 3000 || !isFriend(peer)) return;
    _typedAt[peer] = now;
    unawaited(client?.send(peer, {'k': 'typing'}, live: true, toKey: friends[peer]?.key) ?? Future.value(false));
  }

  Future<String?> sendSnap(List<String> to, File file, {required int mode, int secs = 5, bool shots = false, void Function(double)? onProgress}) async {
    final targets = [for (final id in to) if (friends[id]?.friends ?? false) id];
    if (targets.isEmpty) return 'You need to be friends';
    final canSave = mode == snapKeep;
    try {
      await _ready();
      final ready = await host.prepare(file);
      final blob = await _upload(ready.file, ready.ext, to: targets, days: 7, onProgress: onProgress);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in targets) {
        final f = friends[id]!;
        final sid = _newId();
        final copy = await mediaPath('c_$sid.${ready.ext}');
        await ready.file.copy(copy);
        _streak(f, mine: true);
        final it = PzItem(id: sid, peer: id, mine: true, kind: 'snap', path: copy, mode: mode, secs: secs, canSave: canSave, shots: shots, at: now)..state = 'wait';
        items.add(it);
        _changed();
        if (await _send(id, {'k': 'snap', 'i': sid, 'at': now, 'bl': blob.toJson(), 'm': mode, 's': secs, 'sv': canSave, 'sh': shots, 'n': f.streak})) it.state = '';
        await _alert(id, 'snap', sid);
      }
      _changed();
      return null;
    } catch (e, st) {
      host.log(e, st);
      return _errorOf(e);
    }
  }

  void _streak(PzFriend f, {required bool mine, int? theirN}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (mine) {
      f.mineAt = now;
    } else {
      f.theirsAt = now;
    }
    f.lastAt = now;
    final dead = now - f.streakAt > 48 * 3600 * 1000;
    if (f.mineAt > f.streakAt && f.theirsAt > f.streakAt && (f.streakN == 0 || dead || now - f.streakAt >= 18 * 3600 * 1000)) {
      f.streakN = dead ? 1 : f.streakN + 1;
      f.streakAt = now;
    }
    if (theirN != null && theirN > f.streakN && theirN < 100000) {
      f.streakN = theirN;
      f.streakAt = now;
    }
  }

  Future<void> _dropFile(PzItem it) async {
    if (it.path.isEmpty) return;
    try {
      await File(it.path).delete();
    } catch (_) {}
    it.path = '';
  }

  Future<void> finishedViewing(PzItem it) async {
    final first = it.openedAt == 0;
    if (first) it.openedAt = DateTime.now().millisecondsSinceEpoch;
    if (it.mode != snapKeep) await _dropFile(it);
    _changed();
    if (first) await _send(it.peer, {'k': 'open', 'i': it.id});
  }

  Future<void> screenshotTaken(PzItem it) async => _send(it.peer, {'k': 'shot', 'i': it.id});

  Future<bool> saveSnap(PzItem it) async {
    if (!it.canSave || it.path.isEmpty || !await host.saveToGallery(it.path, it.isVideo)) return false;
    it.saved = true;
    _changed();
    await _send(it.peer, {'k': 'saved', 'i': it.id});
    return true;
  }

  Future<void> deleteThread(String peer) async {
    for (final it in items.where((i) => i.peer == peer).toList()) {
      await _dropFile(it);
      items.remove(it);
    }
    _changed();
  }

  // ── Moving to another phone ───────────────────────────────────────────────

  /// What a new phone needs to be this PeerZ account.
  Future<Map<String, String>?> exportAccount() async {
    await load();
    final k = keys;
    return k == null || !registered ? null : {'k': k.toJson(), 'u': username};
  }

  /// Takes over an account from an old phone. Posts and follows come from the
  /// server; chats stay on the old phone.
  Future<void> importAccount(Map<String, String> account) async {
    final k = await PzKeys.fromJson(account['k'] ?? '');
    if (k == null) return;
    await forgetAccount();
    await host.writeKeys(k.toJson());
    keys = k;
    await host.write('pz_username', account['u'] ?? '');
    host.setOn(true);
  }

  /// Takes PeerZ off this phone without touching the account on the server
  /// (it lives on another phone now).
  Future<void> forgetAccount() async {
    await load();
    stop();
    _save?.cancel();
    friends.clear();
    items.clear();
    stories.clear();
    posts.clear();
    blocked.clear();
    contacts.clear();
    _myKeys.clear();
    _theirKeys.clear();
    _outbox.clear();
    keys = null;
    host.setOn(false);
    await host.writeKeys(null);
    for (final s in ['pz_username', 'pz_told']) {
      await host.write(s, '');
    }
    try {
      final d = await host.dir();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
    host.snapshotChanged();
    notifyListeners();
  }

  // ── Leaving, and clean-up ─────────────────────────────────────────────────

  /// Deletes my PeerZ account on the server and everything on this phone.
  Future<String?> wipe() async {
    if (registered) {
      try {
        await (await _ready()).post('/pz/delete', {});
      } on PzApiError catch (e) {
        return 'Couldn\'t delete it from the server: ${e.message}';
      }
      for (final f in friends.values) {
        if (f.followsMe || f.followingThem) await client?.send(f.id, {'k': 'poke'}, toKey: f.key);
      }
    }
    stop();
    host.setOn(false);
    _save?.cancel();
    friends.clear();
    items.clear();
    stories.clear();
    posts.clear();
    blocked.clear();
    _myKeys.clear();
    _theirKeys.clear();
    _outbox.clear();
    keys = null;
    contacts.clear();
    await host.write('pz_pxin', '');
    await host.writeKeys(null);
    for (final k in ['pz_username', 'pz_name', 'pz_avatar', 'pz_notif', 'pz_bio', 'pz_nq', 'pz_pm', 'pz_accent', 'pz_find', 'pz_full', 'pz_foryou', 'pz_tabs', 'pz_start', 'pz_sort', 'pz_sig', 'pz_otd']) {
      _signals = null;
      await host.write(k, '');
    }
    try {
      final d = await host.dir();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
    setPzAccent(0);
    host.snapshotChanged();
    notifyListeners();
    return null;
  }

  /// Stories go after a day; chat lines after a month.
  Future<void> sweep() async {
    if (!_loaded) return;
    for (final s in stories.where((s) => s.expired).toList()) {
      await _removeStory(s);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final it in items.where((i) => now - i.at > 30 * 86400 * 1000).toList()) {
      await _dropFile(it);
      items.remove(it);
      _changed();
    }
  }

  /// Stops everything (tests).
  Future<void> shutDown() async {
    await flush();
    _closed = true;
    stop();
    _poke?.cancel();
    _save?.cancel();
  }
}
