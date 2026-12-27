import 'dart:math';
import '../features/notify/in_app_banner.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../features/contacts/requests_page.dart' show answerRequest;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:video_compress/video_compress.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/crypto/secure_options.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import '../core/attachments/prepare_attachment.dart';
import '../core/crypto/local_crypt.dart';
import '../core/diagnostics/error_log.dart';
import '../core/identity/identity_service.dart';
import '../core/identity/shared_push_store.dart';
import '../core/notifications/notification_service.dart';
import '../core/people/people.dart';
import '../core/relay/control_messages.dart';
import '../core/relay/relay_service.dart';
import '../core/server/server_registry.dart';
import '../core/settings/app_prefs.dart';
import '../core/settings/settings_service.dart';
import '../data/db/database.dart';
import '../main.dart' show AppLifecycleObserver;
import 'pz_engine.dart';

export 'pz_engine.dart';

/// The snap that is open right now, so a screenshot can be reported.
PzItem? pzOpenSnap;

/// The card sent in a PeerX chat to tell someone about PeerZ.
const pzNudgePrefix = '\u0012pzn:';

/// A PeerZ friend request, sent in a PeerX chat to someone who has PeerZ.
const pzRequestPrefix = '\u0012pzfr:';

/// The quiet note that tells a PeerX contact my PeerZ name.
const pzFindPrefix = '${controlPrefix}pzid:';

final _pzId = RegExp(r'^[0-9a-f]{32}$');

/// The PeerZ ID carried by an invite or a request, or null.
String? pzCardId(String? text) {
  if (text == null) return null;
  final head = text.startsWith(pzNudgePrefix) ? pzNudgePrefix : (text.startsWith(pzRequestPrefix) ? pzRequestPrefix : null);
  if (head == null) return null;
  try {
    final id = (jsonDecode(text.substring(head.length)) as Map<String, dynamic>)['i'];
    return id is String && _pzId.hasMatch(id) ? id : null;
  } catch (_) {
    return null;
  }
}

/// Who a friend request is from (their PeerZ ID and username).
({String id, String username})? parsePzRequest(String? text) {
  if (text == null || !text.startsWith(pzRequestPrefix)) return null;
  final id = pzCardId(text);
  if (id == null) return null;
  try {
    var u = '${(jsonDecode(text.substring(pzRequestPrefix.length)) as Map<String, dynamic>)['u'] ?? ''}';
    if (u.length > 20) u = u.substring(0, 20);
    return (id: id, username: u);
  } catch (_) {
    return null;
  }
}

String? parsePzNudge(String? text) {
  if (text == null || !text.startsWith(pzNudgePrefix)) return null;
  try {
    final j = jsonDecode(text.substring(pzNudgePrefix.length)) as Map<String, dynamic>;
    final n = (j['n'] as String? ?? '').trim();
    return n.length > 40 ? n.substring(0, 40) : n;
  } catch (_) {
    return null;
  }
}

const _secure = FlutterSecureStorage(
  aOptions: pxAndroidSecure,
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
);
const _keysKey = 'peerz_identity';

/// The real phone behind PeerZ.
class _PhoneHost extends PzHost {
  @override
  String read(String key) => SettingsService().rawString(key) ?? '';
  @override
  Future<void> write(String key, String value) => SettingsService().putString(key, value);
  @override
  bool get on => AppPrefs.instance.b('pzOn');
  @override
  void setOn(bool v) => AppPrefs.instance.set('pzOn', v);
  @override
  Future<Directory> dir() async => Directory('${(await getApplicationDocumentsDirectory()).path}/peerz').create(recursive: true);
  @override
  String get serverUrl => ServerRegistry.instance.defaultUrl;
  // Android also leaves a copy in Google's Block Store, which survives the app
  // being deleted. (The iPhone keychain already does.)
  static const _vault = MethodChannel('peerx/blockstore');

  @override
  Future<String?> readKeys() async {
    final here = await _secure.read(key: _keysKey);
    if (here != null || !Platform.isAndroid) {
      if (here != null && Platform.isAndroid && read('pz_vaulted') != '1') await _keepInVault(here);
      return here;
    }
    try {
      final kept = await _vault.invokeMethod<String>('loadKey', _keysKey);
      if (kept == null || kept.isEmpty) return null;
      await _secure.write(key: _keysKey, value: kept);
      return kept;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeKeys(String? json) async {
    json == null ? await _secure.delete(key: _keysKey) : await _secure.write(key: _keysKey, value: json);
    if (Platform.isAndroid) await _keepInVault(json ?? '');
  }

  Future<void> _keepInVault(String value) async {
    try {
      await _vault.invokeMethod('saveKey', {'k': _keysKey, 'v': value});
      await write('pz_vaulted', value.isEmpty ? '' : '1');
    } catch (_) {}
  }

  @override
  Future<String> sealStore(String plain) async => await LocalCrypt().encrypt(plain) ?? plain;
  @override
  Future<String> openStore(String stored) async {
    if (!LocalCrypt.isEncrypted(stored)) return stored;
    if (!LocalCrypt().ready) await LocalCrypt().init();
    return await LocalCrypt().decrypt(stored) ?? stored;
  }

  @override
  Future<Uint8List?> thumbnail(File source, bool video) async {
    try {
      if (video) {
        final frame = await VideoCompress.getByteThumbnail(source.path, quality: 30);
        if (frame == null) return null;
        return await FlutterImageCompress.compressWithList(frame, minWidth: 32, minHeight: 32, quality: 35);
      }
      return await FlutterImageCompress.compressWithFile(source.path, minWidth: 32, minHeight: 32, quality: 35, keepExif: false);
    } catch (_) {
      return null;
    }
  }
  /// PeerZ's notifications go to a random channel this phone listens on, not
  /// to the phone's own token (which PeerX registers), so the server has
  /// nothing that ties the two IDs together.
  @override
  String? get pushToken {
    var topic = read('pz_topic');
    if (topic.isEmpty) {
      final r = Random.secure();
      topic = 'pz_${List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      unawaited(write('pz_topic', topic));
    }
    unawaited(_listen(topic));
    return 'topic:$topic';
  }

  final _listening = <String>{};
  Future<void> _listen(String topic) async {
    if (!_listening.add(topic)) return;
    // An iPhone may need a moment before it can join: try a few times.
    for (var i = 0; i < 5; i++) {
      try {
        await FirebaseMessaging.instance.subscribeToTopic(topic);
        return;
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: 3 << i));
      }
    }
    _listening.remove(topic);
  }

  /// The account is gone: stop listening and pick a new channel next time.
  Future<void> forgetTopic() async {
    final topic = read('pz_topic');
    if (topic.isEmpty) return;
    await write('pz_topic', '');
    _listening.remove(topic);
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
    } catch (_) {}
  }

  @override
  String get peerxId => IdentityService().deviceId;

  @override
  Future<void> addOnPeerx(String id) async {
    final have = await database.contactsDao.getContact(id);
    if (have != null && ['active', 'saved', 'hidden'].contains(have.status)) return;
    await RelayService().sendAddRequest(id);
  }

  /// I said yes to this person: their PeerX request is accepted by itself.
  @override
  Future<void> expectFromPeerx(String id) async {
    await write('pz_pxwait_$id', '${DateTime.now().millisecondsSinceEpoch}');
    for (final r in await database.requestsDao.getPendingRequests()) {
      if (r.fromDeviceId == id) await answerRequest(r, accept: true);
    }
  }

  bool expecting(String id) => DateTime.now().millisecondsSinceEpoch - (int.tryParse(read('pz_pxwait_$id')) ?? 0) < const Duration(days: 7).inMilliseconds;

  @override
  String? get platform => Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : null);
  @override
  bool get foreground => AppLifecycleObserver.isInForeground;
  @override
  String get fallbackName => SettingsService().displayName;
  @override
  String contactName(String id) => People.instance.nameOf(id);
  @override
  void snapshotChanged() => unawaited(SharedPushStore.sync());

  @override
  Future<void> notify(String from, String body, PzTarget target) async {
    try {
      await NotificationService().showPzNotification(peerId: from, body: body, target: target);
    } catch (_) {}
  }

  @override
  void banner(String from, String title, String body, PzTarget target) {
    InAppBanner.peerz(peer: from, title: 'PeerZ · $title', body: body, onTap: () => NotificationService().onPeerZTap?.call(target));
  }

  @override
  Future<({File file, String ext, int durationMs})> prepare(File source) async {
    final lower = source.path.toLowerCase();
    final video = lower.endsWith('.mp4') || lower.endsWith('.mov');
    final made = video
        ? await prepareVideo(path: source.path, name: 'pz.mp4', onProgress: (_, __) {})
        : await prepareAttachment(path: source.path, name: 'pz.jpg', onProgress: (_, __) {}, confirmLarge: (_) async => true);
    final ext = made.kind == 'video' ? 'mp4' : 'jpg';
    final tmp = File('${(await getTemporaryDirectory()).path}/pz_ready_${DateTime.now().microsecondsSinceEpoch}.$ext');
    await tmp.writeAsBytes(made.data);
    return (file: tmp, ext: ext, durationMs: made.durationMs);
  }

  @override
  Future<bool> saveToGallery(String path, bool video) async {
    try {
      video ? await Gal.putVideo(path) : await Gal.putImage(path);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void log(Object error, StackTrace stack) => ErrorLog.note('peerz', error, stack);

  /// The first PeerZ lived on PeerX IDs. Its old data is cleared, once, and
  /// nothing is ever sent to anyone about it.
  @override
  Future<void> beforeLoad() async {
    try {
      // Anything an earlier build still had waiting to send is thrown away.
      await SettingsService().init();
      if (read('pz_legacy').isNotEmpty) await write('pz_legacy', '');
      final d = await dir();
      final f = File('${d.path}/data.json');
      if (!await f.exists()) return;
      final raw = await f.readAsString();
      // Encrypted on disk: written by a current build, nothing to clear.
      if (!raw.trimLeft().startsWith('{')) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['v'] == 2) return;
      await d.delete(recursive: true);
    } catch (e, st) {
      log(e, st);
    }
  }
}

/// PeerZ in the app: the engine, plus the few things that go through PeerX.
class PeerZ extends PeerZBase {
  PeerZ._() : super(_PhoneHost());
  static final PeerZ instance = PeerZ._();

  /// At app start and each time the app comes to the front.
  Future<void> boot() async {
    await load();
    await resumed();
    unawaited(shareFindMe());
  }

  /// A PeerX request from someone I already said yes to on PeerZ.
  bool expectsPeerx(String id) => (host as _PhoneHost).expecting(id);

  @override
  Future<String?> wipe() async {
    final err = await super.wipe();
    if (err == null) await (host as _PhoneHost).forgetTopic();
    return err;
  }

  Future<void> setEnabled(bool on) async {
    await load();
    if (!on) {
      // Tell people to keep quiet towards me before going offline.
      for (final f in friends.values) {
        if (f.followsMe || f.followingThem) await client?.send(f.id, {'k': 'prefs', 'q': pzAlertKinds.keys.toList(), 'pm': const []}, toKey: f.key);
      }
      host.setOn(false);
      stop();
    } else {
      host.setOn(true);
      await start();
      for (final f in friends.values) {
        if (f.followsMe || f.followingThem) unawaited(client?.send(f.id, {'k': 'prefs', 'q': quietKinds.toList(), 'pm': mutedPosts.toList()}, toKey: f.key) ?? Future.value(false));
      }
    }
    notifyListeners();
    host.snapshotChanged();
  }

  /// What goes in my PeerX profile note: nothing about PeerZ any more (apps
  /// with the old PeerZ take this as me having left it).
  Map<String, dynamic> helloMap() => {'on': 0, 'pv': 4};

  String get stamp => '${enabled ? 1 : 0}|$username';

  // ── PeerX contacts ────────────────────────────────────────────────────────

  /// Tells my PeerX contacts my PeerZ name (or that I no longer want to be
  /// found that way). It's a hidden note; nothing shows in the chat.
  Future<void> shareFindMe() async {
    try {
      final share = enabled && registered && findMe;
      final told = host.read('pz_told').split(',').where((e) => e.isNotEmpty).toSet();
      if (!share && told.isEmpty) return;
      final list = await database.contactsDao.getHandshakeContacts();
      // Said again every few days, in case their phone lost it.
      final period = DateTime.now().millisecondsSinceEpoch ~/ const Duration(days: 3).inMilliseconds;
      for (final c in list) {
        if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) continue;
        final mark = '${c.deviceId}:$me:$period';
        if (share && !told.contains(mark)) {
          if (await RelayService().sendEncryptedText(c.deviceId, '$pzFindPrefix${jsonEncode({'i': me, 'u': username})}') != null) {
            told.removeWhere((t) => t.startsWith('${c.deviceId}:'));
            told.add(mark);
          }
        } else if (!share && told.any((t) => t.startsWith('${c.deviceId}:'))) {
          if (await RelayService().sendEncryptedText(c.deviceId, '$pzFindPrefix${jsonEncode({'off': 1})}') != null) {
            told.removeWhere((t) => t.startsWith('${c.deviceId}:'));
          }
        }
      }
      await host.write('pz_told', told.join(','));
    } catch (_) {}
  }

  /// Asks the contacts I don't know to be on PeerZ to say if they are.
  Future<void> askFindMe() async {
    try {
      if (!(enabled && registered && findMe)) return;
      final list = await database.contactsDao.getHandshakeContacts();
      final known = contacts.values.toSet();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final c in list) {
        if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId || known.contains(c.deviceId)) continue;
        final last = int.tryParse(host.read('pz_asked_${c.deviceId}')) ?? 0;
        if (now - last < const Duration(hours: 1).inMilliseconds) continue;
        // Mine goes with the question, so apps that don't answer still learn it.
        if (await RelayService().sendEncryptedText(c.deviceId, '$pzFindPrefix${jsonEncode({'i': me, 'u': username, 'ask': 1})}') != null) {
          await host.write('pz_asked_${c.deviceId}', '$now');
        }
      }
    } catch (_) {}
  }

  Future<void> setFindMe(bool v) async {
    await host.write('pz_find', v ? '1' : '0');
    notifyListeners();
    await shareFindMe();
  }

  /// A PeerX contact's note about their PeerZ name.
  Future<void> contactSaid(String peerxId, String text) async {
    await load();
    try {
      final j = jsonDecode(text.substring(pzFindPrefix.length)) as Map<String, dynamic>;
      contacts.removeWhere((_, v) => v == peerxId);
      final id = j['i'];
      if (j['off'] != 1 && id is String && _pzId.hasMatch(id)) contacts[id] = peerxId;
      await flush();
      notifyListeners();
      if (j['ask'] == 1 && enabled && registered && findMe) {
        final them = await database.contactsDao.getContact(peerxId);
        if (them != null && them.status != 'blocked' && them.status != 'removed') {
          await RelayService().sendEncryptedText(peerxId, '$pzFindPrefix${jsonEncode({'i': me, 'u': username})}');
        }
      }
    } catch (_) {}
  }

  static const nudgeEvery = Duration(hours: 5);

  /// When [id] (a PeerX contact) can be invited again, or null if now.
  DateTime? nudgeAvailable(String id) {
    final last = int.tryParse(host.read('pz_nudge2_$id')) ?? 0;
    final next = DateTime.fromMillisecondsSinceEpoch(last).add(nudgeEvery);
    return next.isAfter(DateTime.now()) ? next : null;
  }

  /// A card in the PeerX chat that tells them what PeerZ is.
  Future<String?> nudge(String id) async {
    if (nudgeAvailable(id) != null) return 'You can invite again in a bit';
    if (!await _sayInPeerX(id, '$pzNudgePrefix${jsonEncode({'n': myName, if (registered) 'i': me})}')) return 'Could not send';
    await host.write('pz_nudge2_$id', '${DateTime.now().millisecondsSinceEpoch}');
    return null;
  }

  /// A friend request to someone I know on PeerX: on PeerZ, and as a card in
  /// our PeerX chat that they can accept there.
  Future<String?> requestOnPeerX(String pzId, String peerxId) async {
    final err = await follow(pzId, tell: false);
    if (err != null) return err;
    if (isFriend(pzId)) return null; // they had already asked me
    if (!await _sayInPeerX(peerxId, '$pzRequestPrefix${jsonEncode({'t': 'Friend request. Update PeerX to answer it', 'i': me, 'u': username})}')) {
      return 'Could not send the card. They can still accept on PeerZ';
    }
    return null;
  }

  /// Keeps who on PeerX a PeerZ ID belongs to.
  Future<void> linkContact(String pzId, String peerxId) async {
    if (contacts[pzId] == peerxId) return;
    contacts.removeWhere((_, v) => v == peerxId);
    contacts[pzId] = peerxId;
    await flush();
    notifyListeners();
  }

  Future<bool> _sayInPeerX(String id, String text) async {
    final msgId = await RelayService().sendEncryptedText(id, text);
    if (msgId == null) return false;
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(id),
      fromId: Value(IdentityService().deviceId),
      ciphertext: const Value(''),
      plaintext: Value(text),
      sentAt: Value(DateTime.now().millisecondsSinceEpoch),
      delivered: const Value(false),
      read: const Value(true),
      messageId: Value(msgId),
      isQueued: const Value(false),
    ));
    return true;
  }

}
