import 'dart:async';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import '../../data/db/database.dart';
import '../crypto/crypto_service.dart';
import '../identity/identity_service.dart';
import '../notes/notes.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';
import 'native_ring.dart';

/// The note my phone sends itself for "Call me".
final fakeCallPrefix = '${controlPrefix}fakecall:';

/// "Call me": my phone rings at a time I pick, from a name I pick. Handy for
/// getting out of something.
///
/// The PeerX server holds an encrypted note to myself and, at that time,
/// rings this phone the way it rings any call, so it works with PeerX
/// closed. The server never sees the name: that stays on this phone.
class FakeCalls {
  FakeCalls._();

  static const _key = 'fake_calls_v1';

  /// Replaced in tests: hands a scheduled ring to the server. Returns an
  /// error to show, or null.
  static Future<String?> Function(String id, int at) toServer = _toServer;
  static Future<String?> Function(String id) cancelOnServer = _cancelOnServer;
  static Future<void> Function({required String callId, required String name}) ring =
      ({required callId, required name}) => NativeRing.show(callId: callId, name: name, sender: IdentityService().deviceId, fake: true);

  static Map<String, dynamic> _all() {
    try {
      return Map<String, dynamic>.from(jsonDecode(SettingsService().rawString(_key) ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> _put(Map<String, dynamic> m) => SettingsService().putString(_key, jsonEncode(m));

  static bool isFake(String callId) => _all().containsKey(callId.toLowerCase());

  static String? nameOf(String callId) => (_all()[callId.toLowerCase()] as Map?)?['n'] as String?;

  /// Sets up a call to this phone at [at] from [name]. Returns an error to
  /// show, or null.
  static Future<String?> schedule(String name, DateTime at) async {
    final n = name.trim().isEmpty ? 'PeerX' : name.trim();
    if (at.isBefore(DateTime.now().add(const Duration(seconds: 10)))) return 'Pick a time a little later';
    final id = const Uuid().v4();
    final err = await toServer(id, at.millisecondsSinceEpoch);
    if (err != null) return err;
    final all = _all()..[id] = {'n': n, 'a': at.millisecondsSinceEpoch};
    // Old ones go after a day.
    all.removeWhere((_, v) => (v as Map)['a'] is num && (v['a'] as num) < DateTime.now().millisecondsSinceEpoch - 86400000);
    await _put(all);
    await Notes.addWithId(id, Note(kind: 'k', title: n, at: at.millisecondsSinceEpoch));
    return null;
  }

  /// Calls it off before it rings.
  static Future<String?> cancel(String id) async {
    final err = await cancelOnServer(id);
    if (err != null) return err;
    await done(id);
    return null;
  }

  /// It rang (or was called off): the card says so.
  static Future<void> done(String id) async {
    final m = await database.messagesDao.getByMessageId(id);
    final n = Note.parse(m?.plaintext);
    if (m != null && n != null && !n.done) await Notes.save(id, n.copy(done: true));
  }

  /// The note to myself arrived while PeerX was running: ring now.
  static Future<void> arrived(String plaintext) async {
    try {
      final id = (jsonDecode(plaintext.substring(fakeCallPrefix.length)) as Map)['i'] as String;
      final name = nameOf(id);
      if (name == null) return; // not one this phone set up
      await ring(callId: id, name: name);
      await done(id);
    } catch (_) {}
  }

  /// Android: rung by a push with PeerX closed. True if it was one of mine.
  static Future<bool> fromPush(Map<String, dynamic> data) async {
    final id = (data['callId'] as String?)?.toLowerCase();
    if (id == null) return false;
    await SettingsService().init();
    final name = nameOf(id);
    if (name == null) return false;
    await ring(callId: id, name: name);
    return true;
  }

  // ── Server ──────────────────────────────────────────────────────────────

  static Future<String?> _toServer(String id, int at) async {
    final relay = RelayService();
    final link = await relay.linkReadyForUrl(RelayService.defaultRelayUrl);
    if (link == null) return 'You are offline. Try again in a moment.';
    final me = IdentityService();
    final crypto = CryptoService();
    final shared = await crypto.deriveSharedSecret(me.keyPair, me.publicKey);
    final payload = await crypto.encrypt('$fakeCallPrefix${jsonEncode({'i': id})}', shared);
    final r = await relay.askServer(link, {
      'type': 'schedule',
      'from': me.deviceId,
      'to': me.deviceId,
      'messageId': id,
      'sentAt': DateTime.now().millisecondsSinceEpoch,
      'payload': payload,
      'at': at,
      'ring': true,
      'ringId': id,
    });
    if (r == null) return 'The server did not answer';
    if (r['scheduled'] != true) return (r['message'] as String?) ?? 'The server refused it';
    return null;
  }

  static Future<String?> _cancelOnServer(String id) async {
    final relay = RelayService();
    final link = await relay.linkReadyForUrl(RelayService.defaultRelayUrl);
    if (link == null) return 'You are offline. Try again in a moment.';
    final r = await relay.askServer(link, {
      'type': 'unschedule',
      'from': IdentityService().deviceId,
      'messageId': id,
      'sentAt': DateTime.now().millisecondsSinceEpoch,
    });
    return r == null ? 'The server did not answer' : null;
  }
}
