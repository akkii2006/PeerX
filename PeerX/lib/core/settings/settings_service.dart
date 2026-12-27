import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Small local preferences: the name others see by default when they add you,
/// and the name you picked for someone while their request is still pending.
class SettingsService {
  SettingsService._();
  static final SettingsService _instance = SettingsService._();
  factory SettingsService() => _instance;

  static const _kDisplayName = 'display_name';
  static const _kPendingPrefix = 'pending_nick_';

  SharedPreferences? _prefs;
  String _displayName = '';

  final _changes = StreamController<String>.broadcast();
  Stream<String> get onDisplayNameChanged => _changes.stream;

  String get displayName => _displayName;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _displayName = _prefs!.getString(_kDisplayName) ?? '';
  }

  Future<void> setDisplayName(String name) async {
    _displayName = name.trim();
    await _prefs?.setString(_kDisplayName, _displayName);
    _changes.add(_displayName);
  }

  /// Names other people announced for themselves, kept by device ID so a
  /// pending request still shows who it's from.
  ///
  /// [verified] is true when the name came from the person themselves (their
  /// code, their request, their answer or their profile). A name that only
  /// came secondhand (from a group list) is kept for display but is not
  /// passed on to others as theirs.
  Future<void> rememberPeerName(String peerId, String? name, {bool verified = true}) async {
    final n = name?.trim() ?? '';
    if (n.isEmpty) return;
    await _prefs?.setString('peer_name_$peerId', n);
    if (verified) await _prefs?.setBool('peer_name_ok_$peerId', true);
  }

  String? peerName(String peerId) => _prefs?.getString('peer_name_$peerId');

  /// Whether [peerName] is known to be what they call themselves.
  bool peerNameVerified(String peerId) => _prefs?.getBool('peer_name_ok_$peerId') ?? false;

  // ── Contact pictures (kept on this phone only) ───────────────────────────

  String? avatarFile(String peerId) => _prefs?.getString('avatar_$peerId');

  Future<void> setAvatarFile(String peerId, String? fileName) async {
    if (fileName == null) {
      await _prefs?.remove('avatar_$peerId');
    } else {
      await _prefs?.setString('avatar_$peerId', fileName);
    }
  }

  // ── Read receipts ─────────────────────────────────────────────────────────

  /// Whether to tell people when you've read their messages.
  bool get readReceipts => _prefs?.getBool('read_receipts') ?? true;

  Future<void> setReadReceipts(bool on) async => _prefs?.setBool('read_receipts', on);

  // ── Last seen ─────────────────────────────────────────────────────────────

  /// When on, this phone shows "last seen" for contacts and lets the relay
  /// announce when you are online. When off, both are hidden.
  bool get showLastSeen => _prefs?.getBool('show_last_seen') ?? true;

  Future<void> setShowLastSeen(bool on) async => _prefs?.setBool('show_last_seen', on);

  /// Last time this phone saw [peerId] online or active, in ms since epoch.
  int? lastSeenOf(String peerId) => _prefs?.getInt('last_seen_$peerId');

  /// Keeps the newest time seen for [peerId]; older reports are ignored.
  Future<void> setLastSeen(String peerId, int ms) async {
    final current = lastSeenOf(peerId);
    if (current != null && current >= ms) return;
    await _prefs?.setInt('last_seen_$peerId', ms);
  }

  // ── Small stored values ───────────────────────────────────────────────────

  String? rawString(String key) => _prefs?.getString(key);

  Future<void> putString(String key, String value) async =>
      _prefs?.setString(key, value);

  Future<void> remove(String key) async => _prefs?.remove(key);

  // ── Hide my contact list from the server ──────────────────────────────────

  /// When on, the phone doesn't give the server its contact list, so the
  /// server can't tell who you follow. Online and typing from others stop.
  bool get hideContactList => _prefs?.getBool('hide_contact_list') ?? false;

  Future<void> setHideContactList(bool on) async => _prefs?.setBool('hide_contact_list', on);

  // ── Sharing my picture and status ─────────────────────────────────────────

  /// Whether my contacts get my picture and status. They only ever travel
  /// phone to phone, encrypted.
  bool get shareProfile => _prefs?.getBool('share_profile') ?? true;

  Future<void> setShareProfile(bool on) async => _prefs?.setBool('share_profile', on);

  /// The status a contact shared with me.
  String? moodOf(String peerId) => _prefs?.getString('peer_mood_$peerId');

  Future<void> setMoodOf(String peerId, String mood) async {
    if (mood.isEmpty) {
      await _prefs?.remove('peer_mood_$peerId');
    } else {
      await _prefs?.setString('peer_mood_$peerId', mood);
    }
  }

  // ── Link previews ─────────────────────────────────────────────────────────

  /// Whether this phone fetches a small preview for links in messages. The
  /// fetch comes from this phone, so the site sees its address.
  bool get linkPreviews => _prefs?.getBool('link_previews') ?? true;

  Future<void> setLinkPreviews(bool on) async => _prefs?.setBool('link_previews', on);

  // ── Muted chats ───────────────────────────────────────────────────────────

  /// -1 means muted until turned back on; otherwise ms since epoch.
  Map<String, int> _mutes() {
    try {
      final raw = _prefs?.getString('mutes');
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, v as int));
    } catch (_) {
      return {};
    }
  }

  bool isMuted(String conversationId) {
    final until = _mutes()[conversationId];
    if (until == null) return false;
    return until == -1 || until > DateTime.now().millisecondsSinceEpoch;
  }

  /// When the mute ends: null if not muted, -1 if indefinite.
  int? muteUntil(String conversationId) => isMuted(conversationId) ? _mutes()[conversationId] : null;

  /// Chats muted right now (for the iOS notification extension).
  Map<String, int> activeMutes() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return {
      for (final e in _mutes().entries)
        if (e.value == -1 || e.value > now) e.key: e.value,
    };
  }

  /// [untilMs] null clears the mute; -1 mutes until turned back on.
  Future<void> setMute(String conversationId, int? untilMs) async {
    final m = activeMutes();
    if (untilMs == null) {
      m.remove(conversationId);
    } else {
      m[conversationId] = untilMs;
    }
    await _prefs?.setString('mutes', jsonEncode(m));
    _muteChanges.add(null);
  }

  final _muteChanges = StreamController<void>.broadcast();
  Stream<void> get onMuteChanged => _muteChanges.stream;

  // ── Files still arriving ──────────────────────────────────────────────────

  List<String> pendingTransfers() => _prefs?.getStringList('pending_transfers') ?? <String>[];

  Future<void> addPendingTransfer(String id) async {
    final l = pendingTransfers();
    if (!l.contains(id)) await _prefs?.setStringList('pending_transfers', [...l, id]);
  }

  Future<void> removePendingTransfer(String id) async {
    final l = pendingTransfers();
    if (l.contains(id)) {
      await _prefs?.setStringList('pending_transfers', l.where((x) => x != id).toList());
    }
  }

  // ── Key verification ──────────────────────────────────────────────────────

  /// The public key that was verified for [peerId], if the safety number was
  /// ever confirmed. Only counts while it still matches the contact's key.
  String? verifiedKey(String peerId) => _prefs?.getString('verified_$peerId');

  Future<void> setVerified(String peerId, String? publicKey) async {
    if (publicKey == null) {
      await _prefs?.remove('verified_$peerId');
    } else {
      await _prefs?.setString('verified_$peerId', publicKey);
    }
  }

  /// A different key than the one we trust, offered for [peerId]. It is never
  /// used unless the person chooses to trust it.
  String? pendingKey(String peerId) => _prefs?.getString('pending_key_$peerId');

  Future<void> setPendingKey(String peerId, String? publicKey) async {
    if (publicKey == null) {
      await _prefs?.remove('pending_key_$peerId');
    } else {
      await _prefs?.setString('pending_key_$peerId', publicKey);
    }
  }

  /// Message IDs the other side dropped because they'd removed us. They're
  /// sent again once that person accepts our new request.
  Future<void> addPendingResend(String peerId, String messageId) async {
    final key  = 'resend_$peerId';
    final list = _prefs?.getStringList(key) ?? <String>[];
    if (list.contains(messageId)) return;
    list.add(messageId);
    await _prefs?.setStringList(key, list);
  }

  Future<List<String>> takePendingResends(String peerId) async {
    final key  = 'resend_$peerId';
    final list = _prefs?.getStringList(key) ?? const <String>[];
    if (list.isNotEmpty) await _prefs?.remove(key);
    return list;
  }

  Future<void> setPendingNickname(String peerId, String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    await _prefs?.setString('$_kPendingPrefix$peerId', n);
  }

  /// Returns the name chosen for [peerId] when the request was sent, and
  /// forgets it.
  Future<String?> takePendingNickname(String peerId) async {
    final key = '$_kPendingPrefix$peerId';
    final n   = _prefs?.getString(key);
    if (n != null) await _prefs?.remove(key);
    return n;
  }
}
