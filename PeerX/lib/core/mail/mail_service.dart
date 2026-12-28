import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart' show SecretBoxAuthenticationError;
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../cloud/cloud_api.dart';
import '../cloud/cloud_store.dart';
import '../crypto/local_crypt.dart';
import '../settings/settings_service.dart';
import 'mail_box.dart';
import 'mail_crypto.dart';
import 'mail_notify.dart';
import 'mail_spam.dart';
import 'mail_pic.dart';

const mailDomain = 'peerx.win';

class MailAddr {
  final String name, kind, dest;
  /// The picture's kind and time ('photo'/'grad'), if it has one.
  final Map<String, dynamic>? pic;
  const MailAddr(this.name, this.kind, this.dest, [this.pic]);
  String get email => '$name@$mailDomain';
  bool get forwarding => kind == 'forward';
}

class MailAlias {
  final String name, parent, dest;
  final bool on, private;
  final int saved;
  const MailAlias(this.name, this.parent, this.on, this.dest, this.private, this.saved);
  String get email => '$name@$mailDomain';
}

class MailDest {
  final String email;
  final bool confirmed;
  const MailDest(this.email, this.confirmed);
}

/// Something to send.
class MailDraft {
  MailDraft({this.id = '', this.from = '', List<String>? to, List<String>? cc, List<String>? bcc, this.subject = '', this.body = '', this.html = '', this.quote = '', List<String>? files, this.inReplyTo = '', List<String>? references})
      : to = to ?? [],
        cc = cc ?? [],
        bcc = bcc ?? [],
        files = files ?? [],
        references = references ?? [];
  String id;
  String from;
  List<String> to, cc, bcc;
  String subject, body;
  /// The formatted body (from the editor). [body] is its plain text.
  String html;
  /// The earlier email, quoted below a reply or forward (HTML).
  String quote;
  List<String> files; // paths on this phone
  String inReplyTo;
  List<String> references;

  Map<String, dynamic> toJson() => {'id': id, 'from': from, 'to': to, 'cc': cc, 'bcc': bcc, 's': subject, 'b': body, 'html': html, 'q': quote, 'f': files, 'irt': inReplyTo, 'ref': references};
  static MailDraft fromJson(Map<String, dynamic> j) => MailDraft(
        id: j['id'] as String? ?? '',
        from: j['from'] as String? ?? '',
        to: [for (final x in j['to'] as List? ?? const []) '$x'],
        cc: [for (final x in j['cc'] as List? ?? const []) '$x'],
        bcc: [for (final x in j['bcc'] as List? ?? const []) '$x'],
        subject: j['s'] as String? ?? '',
        body: j['b'] as String? ?? '',
        html: j['html'] as String? ?? '',
        quote: j['q'] as String? ?? '',
        files: [for (final x in j['f'] as List? ?? const []) '$x'],
        inReplyTo: j['irt'] as String? ?? '',
        references: [for (final x in j['ref'] as List? ?? const []) '$x'],
      );
}

/// Where this phone stands with PeerX Mail.
enum MailStatus { off, notSetUp, ready, elsewhere }

/// PeerX Mail on this phone. It belongs to the PeerX Cloud account: the Cloud
/// key is the only password, and none of it touches PeerX's identity.
class MailService extends ChangeNotifier {
  MailService._();
  static final instance = MailService._();

  @override
  void notifyListeners() {
    if (_account.isNotEmpty) _remember();
    super.notifyListeners();
  }

  static const folders = ['inbox', 'sent', 'drafts', 'archive', 'spam', 'trash'];
  static const allInboxes = '*';

  // Replaced in tests.
  static Future<Directory> Function() baseDir = () async => Directory('${(await getApplicationSupportDirectory()).path}/mail');
  static Future<Directory> Function() tempDir = getTemporaryDirectory;
  static Future<void> Function(String topic, bool on) subscribe = (_, __) async {};
  static Future<void> Function(Map<String, dynamic> shared) sharePush = _sharePush;
  static void Function(String id) playSent = (_) {};

  MailStatus status = MailStatus.off;
  String error = '';
  bool syncing = false;
  String mode = 'device';
  String topic = '';
  List<MailAddr> addresses = [];
  List<MailAlias> aliases = [];
  List<MailDest> dests = [];
  /// 0: as many as you like.
  MailKeys? _keys;
  MailBox? box;
  String _account = '';
  ({int done, int total})? moving; // mail coming in from the other device
  bool movingOut = false;

  CloudApi get _api => CloudStore.instance.api;
  bool get ready => status == MailStatus.ready;
  bool get setUp => status == MailStatus.ready || status == MailStatus.elsewhere;
  /// Set up, or was last time (before the server has answered).
  bool get known => setUp || (status == MailStatus.off && box != null && SettingsService().rawString('mail_set_up') == '1');

  // ── Settings (on this phone) ─────────────────────────────────────────────

  String _k(String k) => 'mail_${_account}_$k';
  String _get(String k, String d) => SettingsService().rawString(_k(k)) ?? d;
  Future<void> _set(String k, String v) async {
    await SettingsService().putString(_k(k), v);
    notifyListeners();
  }

  Map<String, dynamic> _getMap(String k) {
    try {
      return Map<String, dynamic>.from(jsonDecode(_get(k, '{}')) as Map);
    } catch (_) {
      return {};
    }
  }

  String get sid {
    var s = SettingsService().rawString('mail_sid_$_account');
    if (s == null || s.length < 16) {
      final r = Random.secure();
      s = base64Url.encode(List.generate(18, (_) => r.nextInt(256))).replaceAll('=', '');
      unawaited(SettingsService().putString('mail_sid_$_account', s));
    }
    return s;
  }

  String get mainInbox => _get('main', addresses.where((a) => !a.forwarding).map((a) => a.name).firstOrNull ?? allInboxes);
  Future<void> setMainInbox(String v) => _set('main', v);
  String get sendFrom => _get('from', mainInbox == allInboxes ? (mailAddresses.firstOrNull?.name ?? '') : mainInbox);
  Future<void> setSendFrom(String v) => _set('from', v);
  bool get loadImages => _get('img', '1') == '1';
  Future<void> setLoadImages(bool v) => _set('img', v ? '1' : '0');
  Set<String> get imagesFrom => {...(_get('imgfrom', '').split(',')..removeWhere((x) => x.isEmpty))};
  Future<void> allowImagesFrom(String addr) => _set('imgfrom', {...imagesFrom, addr.toLowerCase()}.join(','));
  String get swipeLeft => _get('swl', 'archive');
  Future<void> setSwipeLeft(String v) => _set('swl', v);
  String get swipeRight => _get('swr', 'read');
  Future<void> setSwipeRight(String v) => _set('swr', v);
  String get newSound => _get('snd', 'mail_letter');
  Future<void> setNewSound(String v) async {
    await _set('snd', v);
    await _syncPush();
  }

  String get sentSound => _get('sent', 'sent_swoosh');
  Future<void> setSentSound(String v) => _set('sent', v);
  /// on | quiet | off, for each address.
  String notifyFor(String addr) => _getMap('notif')[addr] as String? ?? 'on';
  Future<void> setNotifyFor(String addr, String v) async {
    await _set('notif', jsonEncode({..._getMap('notif'), addr: v}));
    await _syncPush();
  }

  /// For a computer signed in to Mail (sealed to that browser only): the mail
  /// key, names and signatures, the usual From, whether images load.
  Map<String, dynamic>? webPayload() {
    final k = _keys;
    if (k == null) return null;
    return {'mk': base64Encode(k.seed), 'mp': k.publicB64, 'names': _getMap('names'), 'sigs': _getMap('sigs'), 'from': sendFrom, 'img': loadImages};
  }

  String displayName(String addr) => (_getMap('names')[addr] as String?) ?? '';
  Future<void> setDisplayName(String addr, String v) => _set('names', jsonEncode({..._getMap('names'), addr: v.trim()}));
  String signature(String addr) => (_getMap('sigs')[addr] as String?) ?? '';
  Future<void> setSignature(String addr, String v) => _set('sigs', jsonEncode({..._getMap('sigs'), addr: v}));
  String aliasNote(String alias) => (_getMap('notes')[alias] as String?) ?? '';
  Future<void> setAliasNote(String alias, String v) => _set('notes', jsonEncode({..._getMap('notes'), alias: v.trim()}));
  List<String> get blocked => [for (final x in (jsonDecode(_get('blocked', '[]')) as List)) '$x'];
  Future<void> setBlocked(List<String> v) => _set('blocked', jsonEncode(v.map((x) => x.toLowerCase().trim()).toSet().toList()));
  /// Simple filters: {f: 'from'|'subject'|'to', c: contains, d: folder}.
  List<Map<String, dynamic>> get filters => [for (final x in (jsonDecode(_get('filters', '[]')) as List)) Map<String, dynamic>.from(x as Map)];
  Future<void> setFilters(List<Map<String, dynamic>> v) => _set('filters', jsonEncode(v));
  /// Away reply: {on, from, to (ms, 0 = open), subject, text}.
  Map<String, dynamic> get away => _getMap('away');
  Future<void> setAway(Map<String, dynamic> v) => _set('away', jsonEncode(v));
  bool get inBottomBar => _get('bar', '') == '1';
  bool get bottomBarChosen => _get('bar', '').isNotEmpty;
  Future<void> setInBottomBar(bool v) async {
    await _set('bar', v ? '1' : '0');
    _remember();
  }

  /// Whether the Mail tab was in the bar last time: the bar shows it at once,
  /// before Mail has even reached the server.
  static bool get tabRemembered => SettingsService().rawString('mail_tab_shown') == '1';
  void _remember() {
    if (status == MailStatus.off) return;
    final v = setUp && inBottomBar ? '1' : '0';
    if (SettingsService().rawString('mail_tab_shown') != v) unawaited(SettingsService().putString('mail_tab_shown', v));
    final u = setUp ? '1' : '0';
    if (SettingsService().rawString('mail_set_up') != u) unawaited(SettingsService().putString('mail_set_up', u));
  }

  /// The main address: the inbox Mail opens to, and where new mail comes from.
  Future<void> makeMain(String name) async {
    await setMainInbox(name);
    await setSendFrom(name);
  }

  // ── Spam ──

  late final spam = SpamFilter(() => _get('bayes', '{}'), (v) => _set('bayes', v));

  /// People I've written to: never filtered as spam.
  Set<String> get _knownPeople {
    final b = box;
    if (b == null) return {};
    return {
      for (final m in b.msgs.values)
        if (m.kind == 'sent') ...[...m.to, ...m.cc].map(addrIn),
    };
  }

  /// To, Cc and Bcc suggestions: the people I email most, and most lately.
  List<String> suggestions(String query, {Set<String> skip = const {}}) {
    final b = box;
    if (b == null) return const [];
    final q = query.trim().toLowerCase();
    final now = DateTime.now().millisecondsSinceEpoch;
    final score = <String, double>{};
    final label = <String, String>{};
    void add(String v, double w, int at) {
      final a = addrIn(v);
      if (!a.contains('@') || skip.contains(a) || sendable.contains(a)) return;
      final age = (now - at) / 86400000;
      score[a] = (score[a] ?? 0) + w / (1 + age / 30);
      final n = nameIn(v);
      if (n != a || !label.containsKey(a)) label[a] = n == a ? a : '$n <$a>';
    }
    for (final m in b.msgs.values) {
      if (m.kind == 'sent') {
        for (final t in [...m.to, ...m.cc]) {
          add(t, 3, m.date);
        }
      } else if (m.kind == 'in' && m.folder != 'spam' && m.listId.isEmpty && m.fromAddr.isNotEmpty) {
        add(m.fromName.isEmpty ? m.fromAddr : '${m.fromName} <${m.fromAddr}>', 1, m.date);
      }
    }
    final list = score.keys.where((a) => q.isEmpty || a.contains(q) || label[a]!.toLowerCase().contains(q)).toList()..sort((x, y) => score[y]!.compareTo(score[x]!));
    return [for (final a in list.take(q.isEmpty ? 4 : 6)) label[a]!];
  }

  List<MailAddr> get mailAddresses => addresses.where((a) => !a.forwarding).toList();
  MailAddr? get forwarding => addresses.where((a) => a.forwarding).firstOrNull;
  /// Every address and alias I can send from.
  List<String> get sendable => [
        for (final a in mailAddresses) a.email,
        for (final al in aliases) if (al.on && mailAddresses.any((a) => a.name == al.parent)) al.email,
      ];

  // ── Starting ─────────────────────────────────────────────────────────────

  bool _starting = false;

  /// With PeerX Cloud logged in: load this phone's mail and see where Mail stands.
  Future<void> start() async {
    final store = CloudStore.instance;
    if (!store.loggedIn) {
      status = MailStatus.off;
      notifyListeners();
      return;
    }
    if (_starting) return;
    _starting = true;
    try {
      final k = store.keys!;
      if (_account != k.id || _keys == null) {
        _account = k.id;
        _keys = await MailKeys.fromCloudSeed(k.seed);
        final key = await LocalCrypt().keyBytes() ?? List<int>.from(_keys!.seed);
        final dir = Directory('${(await baseDir()).path}/${k.id.hashCode.toUnsigned(32).toRadixString(16)}');
        box = MailBox(dir, key);
        await box!.load();
        _emptyTrash();
        notifyListeners();
      }
      await refreshMe();
      if (setUp) {
        await _checkSession();
        if (ready) unawaited(sync());
      }
    } catch (_) {
    } finally {
      _starting = false;
    }
  }

  void _apply(Map<String, dynamic> j) {
    mode = j['mode'] as String? ?? 'device';
    topic = j['topic'] as String? ?? '';
    addresses = [for (final a in (j['addresses'] as List? ?? const [])) MailAddr(a['name'] as String, a['kind'] as String, a['dest'] as String? ?? '', a['pic'] is Map ? Map<String, dynamic>.from(a['pic'] as Map) : null)]
      ..sort((x, y) => x.name.compareTo(y.name));
    aliases = [
      for (final a in (j['aliases'] as List? ?? const []))
        MailAlias(a['name'] as String, a['parent'] as String, a['on'] == true, a['dest'] as String? ?? '', a['private'] == true, (a['saved'] as num?)?.toInt() ?? 0),
    ]..sort((x, y) => x.name.compareTo(y.name));
    dests = [for (final d in (j['dests'] as List? ?? const [])) MailDest(d['email'] as String, d['confirmed'] == true)];
    waitingCount = (j['waiting'] as num?)?.toInt() ?? 0;
  }

  /// Mail still on the server for this phone to take (shows as unread at once).
  int waitingCount = 0;

  Future<void> refreshMe() async {
    try {
      _apply(await _api.mailJson('GET', '/mail/me'));
      if (status == MailStatus.off || status == MailStatus.notSetUp) status = MailStatus.ready;
      error = '';
    } on CloudError catch (e) {
      if (e.status == 409) status = MailStatus.notSetUp;
      if (e.status == 403) {
        status = MailStatus.off;
        error = e.message;
      }
    } catch (_) {}
    notifyListeners();
  }

  /// First time: a name, and where mail is kept.
  Future<String?> setup(String name, {required bool cloud}) async {
    final keys = _keys;
    if (keys == null) return 'Log in to PeerX Cloud first';
    try {
      await _api.mailJson('POST', '/mail/setup', {'pub': keys.publicB64});
      _apply(await _api.mailJson('POST', '/mail/address', {'name': name.trim().toLowerCase(), 'kind': 'mail'}));
      await _api.mailJson('POST', '/mail/session', {'sid': sid, 'take': 'fresh'});
      if (cloud) _apply(await _api.mailJson('POST', '/mail/mode', {'sid': sid, 'mode': 'cloud'}));
      status = MailStatus.ready;
      await setMainInbox(name.trim().toLowerCase());
      await welcome('${name.trim().toLowerCase()}@$mailDomain');
      // In the bottom bar by default when PeerX Cloud isn't there.
      if (!bottomBarChosen) await setInBottomBar(!defaultCloudInBar());
      await _syncPush();
      notifyListeners();
      return null;
    } on CloudError catch (e) {
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Mail";
    }
  }

  /// The first email: made on this phone, never sent anywhere.
  Future<void> welcome(String email) async {
    final b = box;
    if (b == null) return;
    const accent = '#0a84ff';
    final html = '<div style="font-size:16px;line-height:1.5">'
        '<p>Your new address:</p>'
        '<p><a href="peerx-copy:$email" style="display:inline-block;padding:12px 16px;border:1px solid $accent;border-radius:12px;background:rgba(10,132,255,0.12);color:$accent;font-size:18px;font-weight:600;text-decoration:none">$email</a></p>'
        '<p style="font-size:13px;color:#8e8e93;margin-top:-6px">Tap to copy</p>'
        '<p>It\'s tied to your PeerX Cloud account. To sign in on a device, log in to PeerX Cloud with your private key.</p>'
        '<p>You can have as many addresses and aliases as you like.</p>'
        '<p>Mail between @peerx.win addresses is end-to-end encrypted. Mail from anywhere else is encrypted the moment it arrives, and only your devices can open it. The server never keeps your mail.</p>'
        '<p>For now, mail you send outside PeerX may land in spam.</p>'
        '</div>';
    final plain = 'Your new address: $email\n\n'
        "It's tied to your PeerX Cloud account. To sign in on a device, log in to PeerX Cloud with your private key.\n\n"
        'You can have as many addresses and aliases as you like.\n\n'
        'Mail between @peerx.win addresses is end-to-end encrypted. Mail from anywhere else is encrypted the moment it arrives, and only your devices can open it. The server never keeps your mail.\n\n'
        'For now, mail you send outside PeerX may land in spam.';
    final mb = MessageBuilder()
      ..from = [const MailAddress('PeerX Mail', 'hello@$mailDomain')]
      ..to = [MailAddress(null, email)]
      ..subject = 'Welcome to PeerX Mail'
      ..date = DateTime.now();
    mb.messageId = '<welcome-${const Uuid().v4()}@$mailDomain>';
    mb.addMultipartAlternative(plainText: plain, htmlText: html);
    final raw = Uint8List.fromList(utf8.encode(mb.buildMimeMessage().renderMessage()));
    final m = parseMail(raw, id: 'welcome-${DateTime.now().millisecondsSinceEpoch}', folder: 'inbox', kind: 'in', rcpt: email);
    await b.add(m, raw);
    await b.save();
  }

  /// Whether PeerX Cloud sits in the bottom bar (set by the app).
  static bool Function() defaultCloudInBar = () => false;

  Future<({bool free, String why})> check(String name) async {
    try {
      final j = await _api.mailJson('POST', '/mail/check', {'name': name.trim().toLowerCase()});
      return (free: j['free'] == true, why: j['why'] as String? ?? '');
    } catch (_) {
      return (free: false, why: '');
    }
  }

  // ── This device or another ───────────────────────────────────────────────

  Future<void> _checkSession() async {
    try {
      final j = await _api.mailJson('GET', '/mail/session?sid=$sid');
      final active = j['active'] == true;
      final move = j['move'];
      if (!active && move is Map) {
        status = MailStatus.elsewhere;
        notifyListeners();
        unawaited(_moveOut(move['to'] as String, {for (final h in (move['have'] as List? ?? const [])) '$h'}));
        return;
      }
      if (!active && (j['current'] as String? ?? '').isEmpty) {
        // Nobody holds Mail yet (just set up elsewhere, or reset): this phone takes it.
        await _api.mailJson('POST', '/mail/session', {'sid': sid, 'take': 'fresh'});
        status = MailStatus.ready;
      } else {
        status = active ? MailStatus.ready : MailStatus.elsewhere;
      }
      await _syncPush();
    } catch (_) {}
    notifyListeners();
  }

  /// Use Mail on this phone. [bring]: the other device sends its mail here.
  Future<String?> useHere({required bool bring}) async {
    try {
      final r = await _api.mailJson('POST', '/mail/session', {'sid': sid, 'take': bring ? 'move' : 'fresh', if (bring) 'have': box?.hashes.toList() ?? const []});
      _apply(r);
      status = MailStatus.ready;
      if (bring && (r['previous'] as String? ?? '').isNotEmpty) moving = (done: 0, total: 0);
      await _syncPush();
      notifyListeners();
      unawaited(sync());
      return null;
    } on CloudError catch (e) {
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Mail";
    }
  }

  /// The other device took Mail and asked for this phone's mail: sealed to
  /// the account itself, so only my own devices can open it.
  Future<void> _moveOut(String to, Set<String> have) async {
    if (movingOut || box == null || _keys == null) return;
    movingOut = true;
    notifyListeners();
    try {
      final list = box!.msgs.values.where((m) => !have.contains(m.hash) && m.kind != 'draft').toList()..sort((a, b) => b.date.compareTo(a.date));
      for (final m in list) {
        final raw = await box!.raw(m.id);
        if (raw == null) continue;
        final head = {'k': 'move', 'f': m.folder, 'r': m.read, 'rc': m.rcpt, 'kind': m.kind, 'e2e': m.e2e, 'd': m.date};
        final sealed = await MailCrypto.seal(_keys!.publicKey, MailCrypto.pack(head, raw));
        await _api.mailBytes('POST', '/mail/move/put?sid=$sid', sealed);
      }
      await _api.mailJson('POST', '/mail/move/done', {'sid': sid});
    } catch (_) {
    } finally {
      movingOut = false;
      notifyListeners();
    }
  }

  Future<String?> setMode(bool cloud) async {
    try {
      _apply(await _api.mailJson('POST', '/mail/mode', {'sid': sid, 'mode': cloud ? 'cloud' : 'device'}));
      if (cloud) {
        unawaited(_toCloudAll());
      } else {
        unawaited(_dropCloudCopies());
      }
      notifyListeners();
      return null;
    } on CloudError catch (e) {
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Mail";
    }
  }

  // ── Notifications ────────────────────────────────────────────────────────

  static const _secure = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(groupId: 'F8WG3W8WKS.com.mistyozai.peerx.shared', accountName: 'peerx_shared', accessibility: KeychainAccessibility.first_unlock),
  );

  /// The notification side (iPhone extension, Android background) needs the
  /// key to open previews, the sound and which addresses are quiet. Kept in
  /// the keychain group only PeerX's own parts read.
  static Future<void> _sharePush(Map<String, dynamic> shared) async {
    try {
      if (shared.isEmpty) {
        await _secure.delete(key: 'mail_push');
      } else {
        await _secure.write(key: 'mail_push', value: jsonEncode(shared));
      }
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> sharedPush() async {
    try {
      final v = await _secure.read(key: 'mail_push');
      return v == null ? null : Map<String, dynamic>.from(jsonDecode(v) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncPush() async {
    final keys = _keys;
    if (topic.isEmpty) return;
    final on = ready && keys != null;
    await subscribe(topic, on);
    if (!on) {
      await sharePush({});
      return;
    }
    final notif = _getMap('notif');
    await sharePush({
      'k': base64Encode(keys.seed),
      'snd': newSound,
      'quiet': [for (final e in notif.entries) if (e.value == 'quiet') e.key],
      'off': [for (final e in notif.entries) if (e.value == 'off') e.key],
    });
  }

  /// Set by the screens: true while PeerX Mail is on screen (no banner then).
  static bool Function() onScreen = () => false;

  /// New mail while the app is open: a quiet banner unless Mail is showing.
  Future<void> newWhileOpen(Map<String, dynamic> data) async {
    if (onScreen()) {
      playSent(newSound.startsWith('mail_') ? newSound : '');
      return;
    }
    await MailNotify.show(data);
  }

  /// A push on Mail's own channel while the app is open.
  Future<void> onPush(Map<String, dynamic> data) async {
    switch (data['pxmail']) {
      case 'new':
        if (ready) await sync();
      case 'move':
      case 'moved':
        await _checkSession();
    }
  }

  // ── Fetching ─────────────────────────────────────────────────────────────

  Future<void> sync() async {
    if (syncing || !ready || box == null || _keys == null) return;
    syncing = true;
    notifyListeners();
    final fresh = <MailMsg>[];
    try {
      final list = (await _api.mailJson('GET', '/mail/waiting?sid=$sid'))['items'] as List? ?? const [];
      final ids = <String>[];
      var n = 0;
      final moved = list.length;
      for (final it in list) {
        final id = it['id'] as String;
        try {
          final blob = await _api.mailBytes('GET', '/mail/waiting/$id?sid=$sid');
          final m = await _take(blob);
          if (m != null) fresh.add(m);
        } catch (e) {
          if (e is CloudError && e.status == 409) {
            status = MailStatus.elsewhere;
            break;
          }
          // Couldn't fetch it: tried again next time. One that can't be
          // opened (damaged, or not for this key) is let go.
          if (e is! FormatException && e is! SecretBoxAuthenticationError) continue;
        }
        ids.add(id);
        n++;
        if (moving != null) moving = (done: n, total: moved);
        if (ids.length >= 20) {
          await box!.save();
          await _api.mailJson('POST', '/mail/ack', {'sid': sid, 'ids': ids.toList()});
          ids.clear();
          notifyListeners();
        }
      }
      await box!.save();
      var left = list.length - n;
      if (ids.isNotEmpty) {
        final r = await _api.mailJson('POST', '/mail/ack', {'sid': sid, 'ids': ids});
        left = (r['left'] as num?)?.toInt() ?? left;
      }
      // What's still on the server (not the count from before this fetch,
      // or the same email counts twice).
      waitingCount = left < 0 ? 0 : left;
      if (mode == 'cloud') await _cloudSync(fresh);
      unawaited(_awayReplies(fresh));
      if (list.isEmpty) moving = null;
      error = '';
    } on CloudError catch (e) {
      if (e.status == 409) status = MailStatus.elsewhere;
      error = e.message;
    } catch (_) {
      error = "Can't reach PeerX Mail";
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// One waiting email: opened, sorted, kept.
  Future<MailMsg?> _take(Uint8List blob) async {
    final plain = await MailCrypto.open(_keys!, blob);
    final p = MailCrypto.unpack(plain);
    final h = p.head;
    final raw = Uint8List.fromList(p.raw);
    final id = const Uuid().v4();
    if (h['k'] == 'move') {
      final m = parseMail(raw, id: id, folder: h['f'] as String? ?? 'inbox', kind: h['kind'] as String? ?? 'in', rcpt: h['rc'] as String? ?? '', e2e: h['e2e'] == true, fallbackDate: (h['d'] as num?)?.toInt());
      m.read = h['r'] == true;
      await box!.add(m, raw);
      return null;
    }
    final kind = h['k'] == 'bounce' ? 'bounce' : 'in';
    final from = '${h['from'] ?? ''}'.toLowerCase();
    // End to end only when sealed by a PeerX Mail phone itself.
    final e2e = h['e2e'] == true && from.endsWith('@$mailDomain');
    final m = parseMail(raw, id: id, folder: 'inbox', kind: kind, rcpt: '${h['to'] ?? ''}', e2e: e2e);
    m.folder = _sortInto(m);
    if (m.folder == 'inbox' && _isSpam(m, raw)) m.folder = 'spam';
    if (!await box!.add(m, raw)) return null;
    return m;
  }

  String _sortInto(MailMsg m) {
    final from = m.fromAddr;
    if (blocked.any((b) => b == from || (b.startsWith('@') && from.endsWith(b)))) return 'trash';
    for (final f in filters) {
      final c = '${f['c'] ?? ''}'.toLowerCase();
      if (c.isEmpty) continue;
      final where = switch (f['f']) { 'subject' => m.subject, 'to' => m.rcpt, _ => '${m.fromName} ${m.fromAddr}' }.toLowerCase();
      if (where.contains(c) && folders.contains(f['d'])) return f['d'] as String;
    }
    return 'inbox';
  }

  /// Spam, by the rules and what I've taught it, unless I've written to them.
  @visibleForTesting
  bool debugIsSpam(MailMsg m, Uint8List raw) => _isSpam(m, raw);

  bool _isSpam(MailMsg m, Uint8List raw) {
    if (m.kind != 'in' || m.e2e) return false;
    if (_knownPeople.contains(m.fromAddr)) return false;
    try {
      final r = spam.check(MimeMessage.parseFromData(raw), fromAddr: m.fromAddr, unverified: m.unverified, text: m.text);
      return r.score >= SpamFilter.threshold;
    } catch (_) {
      return m.unverified;
    }
  }

  // ── Lists ────────────────────────────────────────────────────────────────

  bool _inInbox(MailMsg m, String inbox) {
    if (inbox == allInboxes) return true;
    final mine = {
      '$inbox@$mailDomain',
      for (final al in aliases) if (al.parent == inbox) al.email,
    };
    final r = m.rcpt.replaceAll(RegExp(r'\+[^@]*@'), '@');
    return mine.contains(r) || (m.kind == 'sent' && mine.contains(m.rcpt));
  }

  /// Newest message of each thread in [folder] of [inbox].
  List<MailMsg> threads(String folder, String inbox, {String search = ''}) {
    final b = box;
    if (b == null) return const [];
    final q = search.trim().toLowerCase();
    final latest = <String, MailMsg>{};
    for (final m in b.msgs.values) {
      if (m.folder != folder || !_inInbox(m, inbox)) continue;
      if (q.isNotEmpty && !('${m.subject} ${m.fromName} ${m.fromAddr} ${m.to.join(' ')} ${m.text}'.toLowerCase().contains(q))) continue;
      final cur = latest[m.thread];
      if (cur == null || m.date > cur.date) latest[m.thread] = m;
    }
    return latest.values.toList()..sort((a, b) => b.date.compareTo(a.date));
  }

  /// Every message of a thread (outside Trash, unless the thread is there), oldest first.
  List<MailMsg> thread(String id, {bool trash = false}) {
    final b = box;
    if (b == null) return const [];
    return b.msgs.values.where((m) => m.thread == id && (trash || m.folder != 'trash') && m.kind != 'draft').toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  int unread(String inbox, [String folder = 'inbox']) {
    final b = box;
    if (b == null) return 0;
    final threads = <String>{};
    for (final m in b.msgs.values) {
      if (!m.read && m.folder == folder && _inInbox(m, inbox)) threads.add(m.thread);
    }
    return threads.length;
  }

  /// For the red dot on Chats and the bottom bar.
  int get unreadTotal {
    // Before the server answers, what's on this phone already counts.
    if (status == MailStatus.off) return box != null && tabOrSetUpBefore ? unread(allInboxes) : 0;
    return setUp ? unread(allInboxes) + (ready && !syncing ? waitingCount : 0) : 0;
  }

  /// Mail was set up here last time (the Mail tab, or its envelope, showed).
  bool get tabOrSetUpBefore => SettingsService().rawString('mail_tab_shown') != null && SettingsService().rawString('mail_tab_shown') != '0' || SettingsService().rawString('mail_set_up') == '1';

  int threadUnread(String thread) => box?.msgs.values.where((m) => m.thread == thread && !m.read).length ?? 0;

  // ── Changing mail ────────────────────────────────────────────────────────

  Future<void> markThread(String thread, {bool? read, String? folder}) async {
    final b = box;
    if (b == null) return;
    for (final m in b.msgs.values.where((m) => m.thread == thread)) {
      // "Spam" and "Not spam" teach the filter.
      if (folder != null && m.kind == 'in' && (folder == 'spam') != (m.folder == 'spam')) {
        unawaited(spam.learn('${m.subject} ${m.text}', spam: folder == 'spam'));
      }
      if (read != null) m.read = read;
      if (folder != null && m.kind != 'draft') {
        if (folder == 'trash' && m.folder != 'trash') m.trashedAt = DateTime.now().millisecondsSinceEpoch;
        // Moving out of Spam or Trash, a sent message goes back to Sent.
        m.folder = folder == 'inbox' && m.kind == 'sent' ? 'sent' : folder;
      }
    }
    await b.save();
    _flagsChanged();
    notifyListeners();
  }

  /// Gone for good (from Trash).
  Future<void> deleteThread(String thread) async {
    final b = box;
    if (b == null) return;
    for (final m in b.msgs.values.where((m) => m.thread == thread).toList()) {
      await b.remove(m.id);
      if (mode == 'cloud') unawaited(_dropCloudCopy(m.hash));
    }
    await b.save();
    notifyListeners();
  }

  void _emptyTrash() {
    final b = box;
    if (b == null) return;
    final cut = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    final old = b.msgs.values.where((m) => m.folder == 'trash' && m.trashedAt > 0 && m.trashedAt < cut).map((m) => m.thread).toSet();
    for (final t in old) {
      unawaited(deleteThread(t));
    }
  }

  Future<void> block(String addr) async {
    await setBlocked([...blocked, addr]);
    final b = box;
    if (b == null) return;
    for (final m in b.msgs.values.where((m) => m.fromAddr == addr.toLowerCase() && m.folder == 'inbox')) {
      m.folder = 'trash';
      m.trashedAt = DateTime.now().millisecondsSinceEpoch;
    }
    await b.save();
    notifyListeners();
  }

  Future<MimeMessage?> open(String id) async {
    final raw = await box?.raw(id);
    if (raw == null) return null;
    try {
      return MimeMessage.parseFromData(raw);
    } catch (_) {
      return null;
    }
  }

  // ── Drafts ───────────────────────────────────────────────────────────────

  List<MailDraft> get drafts {
    try {
      return [for (final j in (jsonDecode(_get('drafts', '[]')) as List)) MailDraft.fromJson(Map<String, dynamic>.from(j as Map))]
        ..sort((a, b) => b.id.compareTo(a.id));
    } catch (_) {
      return [];
    }
  }

  Future<void> saveDraft(MailDraft d) async {
    if (d.id.isEmpty) d.id = '${DateTime.now().millisecondsSinceEpoch}';
    final list = drafts.where((x) => x.id != d.id).toList()..add(d);
    // Drafts are text on this phone only, sealed like everything else in settings.
    await _set('drafts', jsonEncode([for (final x in list) x.toJson()]));
  }

  Future<void> dropDraft(String id) async => _set('drafts', jsonEncode([for (final x in drafts.where((x) => x.id != id)) x.toJson()]));

  // ── Sending ──────────────────────────────────────────────────────────────

  final _keyCache = <String, ({String? pub, String kind, int at})>{};

  Future<({String? pub, String kind})> keyOf(String addr) async {
    final a = addr.toLowerCase();
    final c = _keyCache[a];
    if (c != null && DateTime.now().millisecondsSinceEpoch - c.at < 600000) return (pub: c.pub, kind: c.kind);
    final j = await _api.mailJson('GET', '/mail/key?addr=${Uri.encodeQueryComponent(a)}');
    final r = (pub: j['pub'] as String?, kind: j['kind'] as String? ?? 'none');
    _keyCache[a] = (pub: r.pub, kind: r.kind, at: DateTime.now().millisecondsSinceEpoch);
    return r;
  }

  /// Whether everyone on [to] is a PeerX Mail address (end to end).
  Future<bool> allPeerx(List<String> to) async {
    if (to.isEmpty) return false;
    for (final t in to) {
      final a = addrIn(t);
      if (!a.endsWith('@$mailDomain')) return false;
      try {
        if ((await keyOf(a)).kind != 'mail') return false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  static MailAddress parseAddress(String v) {
    final a = addrIn(v);
    final n = nameIn(v);
    return MailAddress(n == a ? null : n, a);
  }

  /// Builds the email itself.
  Future<Uint8List> build(MailDraft d) async {
    final from = d.from.toLowerCase();
    final name = displayName(from.split('@').first);
    final mb = MessageBuilder()
      ..from = [MailAddress(name.isEmpty ? null : name, from)]
      ..to = [for (final t in d.to) parseAddress(t)]
      ..cc = d.cc.isEmpty ? null : [for (final t in d.cc) parseAddress(t)]
      ..subject = d.subject
      ..date = DateTime.now();
    mb.messageId = '<${const Uuid().v4()}@$mailDomain>';
    if (d.inReplyTo.isNotEmpty) {
      mb.addHeader('In-Reply-To', '<${d.inReplyTo}>');
      mb.addHeader('References', [...d.references, d.inReplyTo].toSet().map((x) => '<$x>').join(' '));
    }
    final html = d.html.trim().isNotEmpty ? d.html : _htmlOf(d.body);
    final full = d.quote.isEmpty ? html : '$html<br>${d.quote}';
    final plain = d.html.trim().isNotEmpty ? htmlToText(full) : (d.quote.isEmpty ? d.body : '${d.body}\n\n${htmlToText(d.quote)}');
    mb.addMultipartAlternative(plainText: plain, htmlText: '<div style="font-family:-apple-system,system-ui,sans-serif;font-size:15px;line-height:1.45">$full</div>');
    for (final p in d.files) {
      final f = File(p);
      if (!await f.exists()) continue;
      final name = p.split('/').last;
      mb.addBinary(await f.readAsBytes(), MediaType.guessFromFileName(name), filename: name);
    }
    return Uint8List.fromList(utf8.encode(mb.buildMimeMessage().renderMessage()));
  }

  static String _htmlOf(String text) {
    final esc = text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    return '<div style="font-family:-apple-system,system-ui,sans-serif;font-size:15px;line-height:1.4">${esc.replaceAll('\n', '<br>')}</div>';
  }

  /// Sends a draft. Returns an error to show, or null.
  Future<String?> send(MailDraft d) async {
    if (!ready || _keys == null) return 'Mail is on your other device';
    final from = d.from.toLowerCase();
    if (!sendable.contains(from)) return "You can't send from that address";
    final all = [...d.to, ...d.cc, ...d.bcc].map(addrIn).where((x) => x.contains('@')).toSet().toList();
    if (all.isEmpty) return 'Add someone to send to';
    Uint8List raw;
    try {
      raw = await build(d);
    } catch (_) {
      return "Couldn't attach a file";
    }
    if (raw.length > 25 * 1024 * 1024) return 'Up to 25 MB';
    final outside = <String>[];
    final sealed = <({String to, Uint8List blob, String preview})>[];
    for (final a in all) {
      if (!a.endsWith('@$mailDomain')) {
        outside.add(a);
        continue;
      }
      try {
        final k = await keyOf(a);
        if (k.kind == 'mail' && k.pub != null) {
          final pub = base64Decode(k.pub!);
          final head = {'k': 'in', 'to': a, 'from': from, 'at': DateTime.now().millisecondsSinceEpoch, 'e2e': true};
          final shown = displayName(from.split('@').first);
          final preview = await MailCrypto.seal(pub, utf8.encode('${shown.isEmpty ? from : shown}\n${d.subject}\n$a'));
          sealed.add((to: a, blob: await MailCrypto.seal(pub, MailCrypto.pack(head, raw)), preview: base64Encode(preview)));
        } else {
          outside.add(a); // a forwarding address: the server passes it on
        }
      } catch (_) {
        outside.add(a);
      }
    }
    final parts = <Map<String, dynamic>>[
      if (outside.isNotEmpty) {'kind': 'raw', 'to': outside, 'len': raw.length},
      for (final s in sealed) {'kind': 'e2e', 'to': s.to, 'len': s.blob.length, 'preview': s.preview},
    ];
    final head = utf8.encode(jsonEncode({'from': from, 'parts': parts}));
    final frame = BytesBuilder(copy: false)
      ..add([(head.length >> 24) & 255, (head.length >> 16) & 255, (head.length >> 8) & 255, head.length & 255])
      ..add(head);
    if (outside.isNotEmpty) frame.add(raw);
    for (final s in sealed) {
      frame.add(s.blob);
    }
    try {
      await _api.mailBytes('POST', '/mail/send?sid=$sid', frame.takeBytes());
    } on CloudError catch (e) {
      if (e.status == 409) {
        status = MailStatus.elsewhere;
        notifyListeners();
      }
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Mail";
    }
    // My own copy, in Sent.
    final m = parseMail(raw, id: const Uuid().v4(), folder: 'sent', kind: 'sent', rcpt: from, e2e: sealed.isNotEmpty && outside.isEmpty);
    m.read = true;
    await box!.add(m, raw);
    await box!.save();
    if (d.id.isNotEmpty) await dropDraft(d.id);
    if (mode == 'cloud') unawaited(_toCloud(m, raw));
    playSent(sentSound);
    notifyListeners();
    return null;
  }

  /// Away reply: sent from this phone when it takes new mail, at most once
  /// every 4 days to each person, never to lists or PeerX's own notes.
  Future<void> _awayReplies(List<MailMsg> fresh) async {
    final a = away;
    if (a['on'] != true || fresh.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final from = (a['from'] as num?)?.toInt() ?? 0, to = (a['to'] as num?)?.toInt() ?? 0;
    if (now < from || (to > 0 && now > to)) return;
    final sentTo = _getMap('awaySent');
    for (final m in fresh) {
      if (m.folder != 'inbox' || m.kind != 'in' || m.listId.isNotEmpty || m.fromAddr.isEmpty) continue;
      if (m.fromAddr.startsWith('noreply') || m.fromAddr.startsWith('no-reply') || m.fromAddr.endsWith('@$mailDomain') && m.fromAddr.startsWith('noreply')) continue;
      final last = (sentTo[m.fromAddr] as num?)?.toInt() ?? 0;
      if (now - last < 4 * 86400000) continue;
      final mine = sendable.contains(m.rcpt) ? m.rcpt : sendFrom.isEmpty ? '' : '$sendFrom@$mailDomain';
      if (mine.isEmpty) continue;
      final err = await send(MailDraft(from: mine, to: [m.fromAddr], subject: '${a['subject'] ?? ''}'.isEmpty ? 'Re: ${m.subject}' : '${a['subject']}', body: '${a['text'] ?? ''}', inReplyTo: m.messageId));
      if (err == null) sentTo[m.fromAddr] = now;
    }
    await _set('awaySent', jsonEncode(sentTo));
  }

  // ── Addresses and aliases ────────────────────────────────────────────────

  Future<String?> _call(String path, Map<String, dynamic> body) async {
    try {
      _apply(await _api.mailJson('POST', path, body));
      notifyListeners();
      return null;
    } on CloudError catch (e) {
      return e.message;
    } catch (_) {
      return "Can't reach PeerX Mail";
    }
  }

  // ── Pictures ─────────────────────────────────────────────────────────────

  final _pics = <String, ValueNotifier<MailPic?>>{};
  final _picAt = <String, int>{};

  /// A PeerX Mail address's picture (null: none, show the initial). Fetched
  /// once in a while and kept on this phone.
  ValueListenable<MailPic?> picOf(String addr) {
    final a = addr.toLowerCase().trim();
    final n = _pics.putIfAbsent(a, () {
      final cached = _get('pic_$a', '');
      MailPic? p;
      if (cached.isNotEmpty) {
        try {
          p = MailPic.fromJson(Map<String, dynamic>.from(jsonDecode(cached) as Map));
        } catch (_) {}
      }
      return ValueNotifier(p);
    });
    final last = _picAt[a] ?? 0;
    if (a.endsWith('@$mailDomain') && DateTime.now().millisecondsSinceEpoch - last > 6 * 3600000 && setUp) {
      _picAt[a] = DateTime.now().millisecondsSinceEpoch;
      unawaited(_fetchPic(a));
    }
    return n;
  }

  Future<void> _fetchPic(String a) async {
    try {
      final j = await _api.mailJson('GET', '/mail/picture?addr=${Uri.encodeQueryComponent(a)}');
      final p = MailPic.fromJson(j);
      _pics[a]?.value = p;
      await SettingsService().putString(_k('pic_$a'), p == null ? '' : jsonEncode(p.toJson()));
    } catch (_) {
      _picAt.remove(a);
    }
  }

  /// Sets one of my addresses' picture: [photo] (JPEG), a gradient, or none.
  Future<String?> setPicture(String name, {Uint8List? photo, int? style, int? seed}) async {
    final body = <String, dynamic>{'name': name};
    if (photo != null) {
      body.addAll({'kind': 'photo', 'data': base64Encode(photo)});
    } else if (style != null) {
      body.addAll({'kind': 'grad', 'style': style, 'seed': seed ?? 0});
    } else {
      body['kind'] = 'none';
    }
    final err = await _call('/mail/picture', body);
    if (err == null) {
      final a = '$name@$mailDomain';
      final p = photo != null ? MailPic.photo(photo, DateTime.now().millisecondsSinceEpoch) : (style != null ? MailPic.grad(style, seed ?? 0, DateTime.now().millisecondsSinceEpoch) : null);
      _pics.putIfAbsent(a, () => ValueNotifier(null)).value = p;
      _picAt[a] = DateTime.now().millisecondsSinceEpoch;
      await SettingsService().putString(_k('pic_$a'), p == null ? '' : jsonEncode(p.toJson()));
    }
    return err;
  }

  Future<String?> newAddress(String name, {bool forwarding = false, String dest = ''}) =>
      _call('/mail/address', {'name': name.trim().toLowerCase(), 'kind': forwarding ? 'forward' : 'mail', if (dest.isNotEmpty) 'dest': dest.trim().toLowerCase()});
  Future<String?> rename(String from, String to, {bool release = false}) async {
    final err = await _call('/mail/address/rename', {'from': from, 'to': to.trim().toLowerCase(), if (release) 'release': true});
    if (err == null) {
      if (mainInbox == from) await setMainInbox(to.trim().toLowerCase());
      if (sendFrom == from) await setSendFrom(to.trim().toLowerCase());
      for (final k in ['names', 'sigs', 'notif']) {
        final m = _getMap(k);
        if (m.containsKey(from)) await _set(k, jsonEncode({...m, to.trim().toLowerCase(): m[from]}..remove(from)));
      }
    }
    return err;
  }

  Future<String?> deleteAddress(String name, {bool release = false}) => _call('/mail/address/delete', {'name': name, if (release) 'release': true});
  Future<String?> setForwardDest(String dest) => _call('/mail/forward/dest', {'dest': dest.trim().toLowerCase()});

  /// A new alias; [name] empty makes a random one. Returns (error, created name).
  Future<(String?, String)> newAlias(String parent, {String name = '', String dest = ''}) async {
    try {
      final j = await _api.mailJson('POST', '/mail/alias', {'parent': parent, if (name.trim().isNotEmpty) 'name': name.trim().toLowerCase(), if (dest.isNotEmpty) 'dest': dest.trim().toLowerCase()});
      _apply(j);
      notifyListeners();
      return (null, j['created'] as String? ?? '');
    } on CloudError catch (e) {
      return (e.message, '');
    } catch (_) {
      return ("Can't reach PeerX Mail", '');
    }
  }

  Future<String?> updateAlias(String name, {bool? on, String? dest, bool? private}) =>
      _call('/mail/alias/update', {'name': name, if (on != null) 'on': on, if (dest != null) 'dest': dest.trim().toLowerCase(), if (private != null) 'private': private});
  Future<String?> deleteAlias(String name, {bool release = false}) => _call('/mail/alias/delete', {'name': name, if (release) 'release': true});
  Future<String?> forgetSenders(String alias) => _call('/mail/alias/forget', {'name': alias});
  Future<String?> addDest(String email, {bool resend = false}) => _call('/mail/dest', {'email': email.trim().toLowerCase(), if (resend) 'resend': true});
  Future<String?> deleteDest(String email) => _call('/mail/dest/delete', {'email': email});

  // ── Mail in PeerX Cloud ──────────────────────────────────────────────────
  //
  // Each email is a hidden Cloud file (sealed like every Cloud file), named
  // by its hash; read/folder state is one more hidden file. Any number of
  // devices then share the same mail.

  static const _stateName = 'peerx-mail-state';
  Timer? _flagTimer;

  void _flagsChanged() {
    if (mode != 'cloud') return;
    _flagTimer?.cancel();
    _flagTimer = Timer(const Duration(seconds: 4), () => unawaited(_pushFlags()));
  }

  Future<void> _pushFlags() async {
    final b = box;
    if (b == null) return;
    final state = {for (final m in b.msgs.values) m.hash: {'f': m.folder, 'r': m.read}};
    final tmp = File('${(await tempDir()).path}/$_stateName');
    await tmp.writeAsString(jsonEncode(state));
    final old = CloudStore.instance.hiddenItems.where((i) => i.name == _stateName).firstOrNull;
    await CloudStore.instance.upload(tmp.path, name: _stateName, mime: 'application/json', hidden: true, replaces: old?.id);
  }

  Future<void> _toCloud(MailMsg m, Uint8List raw) async {
    if (CloudStore.instance.hiddenItems.any((i) => i.name == 'mail-${m.hash}')) return;
    final tmp = File('${(await tempDir()).path}/mail-${m.hash}');
    await tmp.writeAsBytes(raw);
    final head = jsonEncode({'kind': m.kind, 'rc': m.rcpt, 'e2e': m.e2e});
    await CloudStore.instance.upload(tmp.path, name: 'mail-${m.hash}', mime: 'message/rfc822;$head', hidden: true);
  }

  Future<void> _toCloudAll() async {
    final b = box;
    if (b == null) return;
    await CloudStore.instance.refresh();
    for (final m in b.msgs.values.toList()) {
      final raw = await b.raw(m.id);
      if (raw != null) await _toCloud(m, raw);
    }
    await _pushFlags();
  }

  Future<void> _dropCloudCopy(String hash) async {
    final it = CloudStore.instance.hiddenItems.where((i) => i.name == 'mail-$hash').toList();
    if (it.isNotEmpty) await CloudStore.instance.delete(it);
  }

  Future<void> _dropCloudCopies() async {
    await CloudStore.instance.refresh();
    final it = CloudStore.instance.hiddenItems.where((i) => i.name.startsWith('mail-') || i.name == _stateName).toList();
    if (it.isNotEmpty) await CloudStore.instance.delete(it);
  }

  /// New mail goes up; mail another device put there comes down; folders and
  /// read marks follow the shared state.
  Future<void> _cloudSync(List<MailMsg> fresh) async {
    final b = box;
    if (b == null) return;
    for (final m in fresh) {
      final raw = await b.raw(m.id);
      if (raw != null) await _toCloud(m, raw);
    }
    await CloudStore.instance.refresh();
    for (final it in CloudStore.instance.hiddenItems.where((i) => i.name.startsWith('mail-'))) {
      final h = it.name.substring(5);
      if (b.hasHash(h)) continue;
      try {
        final f = await CloudStore.instance.open(it);
        final raw = await f.readAsBytes();
        Map<String, dynamic> head = {};
        final semi = it.meta.mime.indexOf(';');
        if (semi > 0) head = Map<String, dynamic>.from(jsonDecode(it.meta.mime.substring(semi + 1)) as Map);
        final kind = head['kind'] as String? ?? 'in';
        final m = parseMail(raw, id: const Uuid().v4(), folder: kind == 'sent' ? 'sent' : 'inbox', kind: kind, rcpt: head['rc'] as String? ?? '', e2e: head['e2e'] == true);
        m.read = kind == 'sent';
        await b.add(m, raw);
        try {
          await f.delete();
        } catch (_) {}
      } catch (_) {}
    }
    final st = CloudStore.instance.hiddenItems.where((i) => i.name == _stateName).firstOrNull;
    if (st != null) {
      try {
        final f = await CloudStore.instance.open(st);
        final flags = Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
        for (final m in b.msgs.values) {
          final s = flags[m.hash];
          if (s is Map) {
            m.folder = s['f'] as String? ?? m.folder;
            m.read = s['r'] == true || m.read;
          }
        }
      } catch (_) {}
    }
    await b.save();
  }

  /// Logged out of Cloud on this phone: Mail goes quiet here (mail kept on
  /// the phone stays sealed until the same account logs in again).
  Future<void> loggedOut() async {
    if (topic.isNotEmpty) await subscribe(topic, false);
    await sharePush({});
    status = MailStatus.off;
    addresses = [];
    aliases = [];
    dests = [];
    box = null;
    _keys = null;
    _account = '';
    unawaited(SettingsService().putString('mail_tab_shown', '0'));
    notifyListeners();
  }
}
