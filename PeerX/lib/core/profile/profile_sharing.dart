import 'dart:async';
import 'dart:convert';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../people/people.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../settings/app_prefs.dart';
import '../settings/settings_service.dart';
import 'avatar_store.dart';
import '../../peerz/pz_store.dart';

/// Shares my picture and status with my contacts, phone to phone. Each note is
/// encrypted like a message, so the server stores nothing extra. A contact
/// who is offline gets it from the server's normal 24-hour queue (held there
/// like a message, so no other note replaces it); if it sits there nearly a
/// day unread it is sent again, and anyone who missed it gets it the next
/// time they come online.
class ProfileSharing {
  ProfileSharing._();
  static final ProfileSharing instance = ProfileSharing._();

  Timer? _debounce;
  String _lastMood = '';
  String _lastPic = '';
  String _lastName = '';
  String _lastPay = '';
  final _sentTo = <String, String>{}; // contact -> what they last got
  final _queuedAt = <String, int>{}; // contact -> when it was left waiting for them
  static const _requeueAfter = 20 * 3600 * 1000; // the server keeps 24 hours

  void start() {
    _lastMood = AppPrefs.instance.mood;
    _lastPic = AvatarStore.fileNameFor(IdentityService().deviceId) ?? '';
    try {
      final raw = SettingsService().rawString('profile_sent_to');
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) => _sentTo[k as String] = v as String);
      }
      final q = SettingsService().rawString('profile_queued_at');
      if (q != null) {
        (jsonDecode(q) as Map).forEach((k, v) => _queuedAt[k as String] = (v as num).toInt());
      }
    } catch (_) {}
    _lastName = SettingsService().displayName;
    AppPrefs.instance.addListener(_changed);
    PeerZ.instance.addListener(_changed);
    AvatarStore.changes.addListener(_changed);
    SettingsService().onDisplayNameChanged.listen((_) => _changed());
  }

  String get _stamp => '${AppPrefs.instance.mood}|${AvatarStore.fileNameFor(IdentityService().deviceId) ?? ''}|${SettingsService().displayName}|${PeerZ.instance.enabled}|${PeerZ.instance.myName}|${PeerZ.instance.myAvatar.v.join(',')}';

  void _changed() {
    final mood = AppPrefs.instance.mood;
    final pic = AvatarStore.fileNameFor(IdentityService().deviceId) ?? '';
    final name = SettingsService().displayName;
    if (mood == _lastMood && pic == _lastPic && name == _lastName) return;
    _lastMood = mood;
    _lastPic = pic;
    _lastName = name;
    // Typing a status fires on every key; wait until they stop.
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () => sendToAll());
  }

  /// Whether [peerId] still needs the current profile: never had it, or it
  /// was left waiting for them so long the server may have let it go.
  bool _needs(String peerId) {
    if (_sentTo[peerId] != _stamp) return true;
    final at = _queuedAt[peerId];
    return at != null && DateTime.now().millisecondsSinceEpoch - at > _requeueAfter;
  }

  /// Sends the current profile to every contact: straight to those online,
  /// left in the server's queue for those who aren't (both phones need not be
  /// on at the same time).
  Future<void> sendToAll() async {
    if (!SettingsService().shareProfile) return;
    final contacts = await database.contactsDao.getHandshakeContacts();
    for (final c in contacts) {
      if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) continue;
      if (!_needs(c.deviceId)) continue;
      await _send(c.deviceId);
    }
  }

  /// When a contact comes online or writes to me, send them the profile if
  /// they haven't had the current one.
  Future<void> maybeSend(String peerId) async {
    if (!SettingsService().shareProfile) return;
    if (!_needs(peerId)) return;
    final c = await database.contactsDao.getContact(peerId);
    if (c == null || c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) return;
    await _send(peerId);
  }

  Future<void> _send(String peerId) async {
    final id = IdentityService().deviceId;
    final bytes = await AvatarStore.smallCopyOfMine(id);
    final note = profileSignal(
      version: DateTime.now().millisecondsSinceEpoch,
      mood: AppPrefs.instance.mood,
      pic: bytes == null ? null : base64Encode(bytes),
      clearPic: bytes == null,
      picVersion: AvatarStore.fileNameFor(id) ?? '',
      name: SettingsService().displayName,
      pz: PeerZ.instance.helloMap(),
    );
    // Never wakes or alerts the phone. Someone offline gets it kept for them.
    final online = RelayService().isOnline(peerId);
    if (!await RelayService().sendProfileNote(peerId, note, keep: !online)) return;
    _sentTo[peerId] = _stamp;
    if (online) {
      _queuedAt.remove(peerId);
    } else {
      _queuedAt[peerId] = DateTime.now().millisecondsSinceEpoch;
    }
    await SettingsService().putString('profile_sent_to', jsonEncode(_sentTo));
    await SettingsService().putString('profile_queued_at', jsonEncode(_queuedAt));
  }

  /// A contact's profile arrived.
  static Future<void> receive(String from, ({int version, String mood, String? pic, bool clearPic, String picVersion, String name}) p) async {
    final c = await database.contactsDao.getContact(from);
    if (c == null || c.status == 'blocked' || c.status == 'removed') return;
    // The name they chose for themselves. This is what a group shows others,
    // and it replaces anything a nickname once left in its place.
    if (p.name.isNotEmpty && SettingsService().peerName(from) != p.name) {
      await SettingsService().rememberPeerName(from, p.name);
      People.instance.refreshNames();
    }
    await SettingsService().setMoodOf(from, p.mood);
    if (p.pic != null) {
      try {
        final bytes = base64Decode(p.pic!);
        if (bytes.length <= 250000 && AvatarStore.theirVersion(from) != p.picVersion) {
          await AvatarStore.saveTheirs(from, p.picVersion, bytes);
        }
      } catch (_) {}
    } else if (p.clearPic) {
      await AvatarStore.saveTheirs(from, '', null);
    }
    AvatarStore.changes.value++;
  }
}
