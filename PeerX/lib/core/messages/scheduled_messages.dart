import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../relay/relay_service.dart';
import '../settings/settings_service.dart';

class ScheduledMsg {
  final String id;      // becomes the message's ID when it is sent
  final String peer;
  final String text;
  final int at;         // when it goes, ms since epoch
  final String server;  // the server holding it
  const ScheduledMsg({required this.id, required this.peer, required this.text, required this.at, required this.server});

  DateTime get when => DateTime.fromMillisecondsSinceEpoch(at);

  ScheduledMsg copy({String? text, int? at, String? server}) =>
      ScheduledMsg(id: id, peer: peer, text: text ?? this.text, at: at ?? this.at, server: server ?? this.server);

  Map<String, dynamic> toJson() => {'i': id, 'p': peer, 't': text, 'a': at, 's': server};
}

/// Messages set to go later. The server holds the encrypted message and
/// sends it at the chosen time, even if this phone is off. This phone keeps
/// the list, so each one can be edited, moved, sent now or deleted first.
class ScheduledMessages extends ChangeNotifier {
  ScheduledMessages._();
  static final ScheduledMessages instance = ScheduledMessages._();

  static const _key = 'scheduled_msgs_v1';
  static const maxAhead = Duration(days: 60);

  final _items = <ScheduledMsg>[];
  bool _loaded = false;
  Timer? _tick;

  void start() {
    _load();
    _tick ??= Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_landDue()));
    unawaited(_landDue());
  }

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      for (final e in jsonDecode(raw) as List) {
        final m = e as Map;
        _items.add(ScheduledMsg(id: m['i'] as String, peer: m['p'] as String, text: m['t'] as String, at: (m['a'] as num).toInt(), server: m['s'] as String));
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    notifyListeners();
    await SettingsService().putString(_key, jsonEncode([for (final m in _items) m.toJson()]));
  }

  List<ScheduledMsg> of(String peerId) {
    _load();
    return _items.where((m) => m.peer == peerId).toList()..sort((a, b) => a.at.compareTo(b.at));
  }

  int count(String peerId) => of(peerId).length;

  // ── Talking to the server ─────────────────────────────────────────────────

  Map<String, dynamic> _envelope(String type, String id, {String? peer, String? payload, int? at}) => {
        'type': type,
        'from': IdentityService().deviceId,
        'messageId': id,
        'sentAt': DateTime.now().millisecondsSinceEpoch,
        if (peer != null) 'to': peer,
        if (payload != null) 'payload': payload,
        if (at != null) 'at': at,
      };

  String _why(Map<String, dynamic>? r) {
    if (r == null) return 'The server did not answer. It may not support scheduled messages.';
    final m = r['message'] as String?;
    return (m == null || m.isEmpty) ? 'The server refused it' : m[0].toUpperCase() + m.substring(1);
  }

  /// Schedules [text] for [peerId]. Returns an error message, or null when
  /// the server has taken it.
  Future<String?> schedule(String peerId, String text, DateTime when) async {
    _load();
    final t = text.trim();
    if (t.isEmpty) return 'Write a message first';
    if (when.isBefore(DateTime.now().add(const Duration(seconds: 30)))) return 'Pick a time a little later';
    if (when.isAfter(DateTime.now().add(maxAhead))) return 'Pick a time within 60 days';
    final link = await RelayService().linkReadyFor(peerId);
    if (link == null) return 'You are offline. Try again in a moment.';
    final cipher = await RelayService().encryptForPeer(peerId, t);
    if (cipher == null) return 'Could not prepare the message';
    final id = const Uuid().v4();
    final r = await RelayService().askServer(link, _envelope('schedule', id, peer: peerId, payload: cipher, at: when.millisecondsSinceEpoch));
    if (r == null || r['scheduled'] != true) return _why(r);
    _items.add(ScheduledMsg(id: id, peer: peerId, text: t, at: when.millisecondsSinceEpoch, server: link.url));
    await _save();
    return null;
  }

  /// Changes the words and/or the time of one that has not gone yet.
  Future<String?> change(ScheduledMsg m, {String? text, DateTime? when}) async {
    final newText = (text ?? m.text).trim();
    final newAt = (when ?? m.when).millisecondsSinceEpoch;
    if (newText.isEmpty) return 'Write a message first';
    if (newAt < DateTime.now().millisecondsSinceEpoch + 30000) return 'Pick a time a little later';
    final link = await RelayService().linkReadyForUrl(m.server);
    if (link == null) return 'Could not reach the server holding it';
    final cipher = await RelayService().encryptForPeer(m.peer, newText);
    if (cipher == null) return 'Could not prepare the message';
    // Same message ID: the server replaces what it holds.
    final r = await RelayService().askServer(link, _envelope('schedule', m.id, peer: m.peer, payload: cipher, at: newAt));
    if (r == null || r['scheduled'] != true) return _why(r);
    final i = _items.indexWhere((x) => x.id == m.id);
    if (i >= 0) _items[i] = m.copy(text: newText, at: newAt);
    await _save();
    return null;
  }

  /// Deletes one before it goes.
  Future<String?> cancel(ScheduledMsg m) async {
    final link = await RelayService().linkReadyForUrl(m.server);
    if (link == null) return 'Could not reach the server holding it';
    final r = await RelayService().askServer(link, _envelope('unschedule', m.id));
    if (r == null) return 'The server did not answer';
    _items.removeWhere((x) => x.id == m.id);
    await _save();
    return null;
  }

  /// Sends one right now instead of waiting.
  Future<String?> sendNow(ScheduledMsg m) async {
    final link = await RelayService().linkReadyForUrl(m.server);
    if (link == null) return 'Could not reach the server holding it';
    final r = await RelayService().askServer(link, _envelope('unschedule', m.id));
    if (r == null) return 'The server did not answer';
    // If it had just gone (cancelled: false) it is already on its way.
    if (r['cancelled'] == true) {
      final id = await RelayService().sendEncryptedText(m.peer, m.text, messageId: m.id);
      if (id == null) return 'Could not send it';
    }
    _items.removeWhere((x) => x.id == m.id);
    await _save();
    await _record(m.copy(at: DateTime.now().millisecondsSinceEpoch), delivered: false);
    return null;
  }

  // ── When they go ──────────────────────────────────────────────────────────

  /// The server says it sent one (this phone was connected at the time).
  void onFired(String id, bool delivered) {
    final i = _items.indexWhere((x) => x.id == id);
    if (i < 0) return;
    final m = _items.removeAt(i);
    unawaited(_save());
    unawaited(_record(m, delivered: delivered));
  }

  /// Anything past its time and not confirmed by the server is treated as sent,
  /// so it shows up in the chat.
  Future<void> _landDue() async {
    _load();
    final cutoff = DateTime.now().millisecondsSinceEpoch - 10000;
    final due = _items.where((m) => m.at <= cutoff).toList();
    if (due.isEmpty) return;
    for (final m in due) {
      _items.removeWhere((x) => x.id == m.id);
      await _record(m, delivered: false);
    }
    await _save();
  }

  /// Puts the message in the chat as sent.
  Future<void> _record(ScheduledMsg m, {required bool delivered}) async {
    if (await database.messagesDao.getByMessageId(m.id) != null) return;
    await database.messagesDao.insertMessage(MessagesCompanion(
      conversationId: Value(m.peer),
      fromId: Value(IdentityService().deviceId),
      ciphertext: const Value(''),
      plaintext: Value(m.text),
      sentAt: Value(m.at),
      delivered: Value(delivered),
      read: const Value(true),
      messageId: Value(m.id),
      isQueued: const Value(false),
    ));
  }
}
