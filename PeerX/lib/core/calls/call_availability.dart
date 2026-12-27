import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../data/db/database.dart';
import '../relay/control_messages.dart';
import '../relay/relay_service.dart';
import '../settings/app_prefs.dart';
import '../settings/settings_service.dart';

/// Tells contacts whether I take calls, phone to phone (an encrypted silent
/// note), so their call buttons for me go away when I turn calls off.
class CallAvailability extends ChangeNotifier {
  CallAvailability._();
  static final CallAvailability instance = CallAvailability._();

  static const _kSent = 'calls_sent_to';
  static const _kOff = 'calls_off_peers';
  final _sentTo = <String, bool>{}; // contact -> what they last got
  final _off = <String>{}; // contacts who turned calls off

  bool get _mine => AppPrefs.instance.b('allowCalls');

  /// False when [peerId] has turned calls off.
  bool takesCalls(String peerId) => !_off.contains(peerId);

  void start() {
    try {
      final raw = SettingsService().rawString(_kSent);
      if (raw != null) (jsonDecode(raw) as Map).forEach((k, v) => _sentTo[k as String] = v as bool);
      final off = SettingsService().rawString(_kOff);
      if (off != null) _off.addAll((jsonDecode(off) as List).whereType<String>());
    } catch (_) {}
  }

  /// My setting changed: everyone needs to hear it.
  Future<void> changed() async {
    _sentTo.clear();
    await sendToAll();
  }

  Future<void> sendToAll() async {
    final contacts = await database.contactsDao.getHandshakeContacts();
    for (final c in contacts) {
      if (c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) continue;
      if (_sentTo[c.deviceId] == _mine) continue;
      await _send(c.deviceId);
    }
  }

  /// When a contact writes or comes online, tell them if they're out of date.
  Future<void> maybeSend(String peerId) async {
    if (_sentTo[peerId] == _mine) return;
    // Nobody needs telling that calls are on, unless they heard "off" before.
    if (_mine && !_sentTo.containsKey(peerId)) return;
    final c = await database.contactsDao.getContact(peerId);
    if (c == null || c.status == 'blocked' || c.status == 'removed' || c.publicKey == c.deviceId) return;
    await _send(peerId);
  }

  Future<void> _send(String peerId) async {
    final on = _mine;
    if (!await RelayService().sendProfileNote(peerId, callsSignal(on))) return;
    if (!RelayService().isOnline(peerId)) return; // an offline note can be replaced; sent again when they are online
    _sentTo[peerId] = on;
    await SettingsService().putString(_kSent, jsonEncode(_sentTo));
  }

  /// A contact told me whether they take calls.
  Future<void> receive(String from, bool on) async {
    final changed = on ? _off.remove(from) : _off.add(from);
    if (!changed) return;
    await SettingsService().putString(_kOff, jsonEncode(_off.toList()));
    notifyListeners();
  }
}
