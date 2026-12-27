import 'dart:async';
import 'dart:convert';
import '../../data/db/database.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';
import 'server_registry.dart';

/// Tells contacts which servers I use, phone to phone, so they can reach me
/// even when they are on a different server. Same idea as profile sharing:
/// an encrypted silent note, nothing stored by the server beyond the usual.
class ServerSharing {
  ServerSharing._();
  static final ServerSharing instance = ServerSharing._();

  static const _kSent = 'servers_sent_to';
  final _sentTo = <String, String>{}; // contact -> list they last got
  Timer? _debounce;

  String get _stamp => ServerRegistry.instance.enabledUrls.join(',');

  void start() {
    try {
      final raw = SettingsService().rawString(_kSent);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) => _sentTo[k as String] = v as String);
      }
    } catch (_) {}
    ServerRegistry.instance.addListener(_changed);
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () {
      _sentTo.clear(); // everyone needs the new list
      unawaited(sendToAll());
    });
  }

  Future<void> sendToAll() async {
    final contacts = await database.contactsDao.getHandshakeContacts();
    for (final c in contacts) {
      if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) continue;
      if (_sentTo[c.deviceId] == _stamp) continue;
      await _send(c.deviceId);
    }
  }

  /// When a contact writes to me or comes online, give them my list if they
  /// haven't had the current one.
  Future<void> maybeSend(String peerId) async {
    if (_sentTo[peerId] == _stamp) return;
    final c = await database.contactsDao.getContact(peerId);
    if (c == null || c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) return;
    await _send(peerId);
  }

  Future<void> _send(String peerId) async {
    final urls = ServerRegistry.instance.enabledUrls;
    if (urls.isEmpty) return;
    final stamp = _stamp;
    if (!await RelayService().sendProfileNote(peerId, serversSignal(urls))) return;
    if (!RelayService().isOnline(peerId)) return; // an offline note can be replaced; sent again when they are online
    _sentTo[peerId] = stamp;
    await SettingsService().putString(_kSent, jsonEncode(_sentTo));
  }

  /// A contact's server list arrived.
  static Future<void> receive(String from, List<String> urls) async {
    final c = await database.contactsDao.getContact(from);
    if (c == null || c.status == 'blocked' || c.status == 'removed') return;
    await ContactServers.instance.set(from, urls);
  }
}
