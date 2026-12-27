import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../settings/settings_service.dart';

/// A starred message: which chat it is in and its id.
class StarRef {
  final String conversationId;
  final String messageId;
  const StarRef(this.conversationId, this.messageId);
}

/// Things this phone remembers about messages: which were edited, which are
/// pinned in a chat, and which are starred. Pins and stars are private to this
/// phone; "edited" is set on both phones when an edit arrives.
class MessageMarks extends ChangeNotifier {
  MessageMarks._();
  static final MessageMarks _instance = MessageMarks._();
  factory MessageMarks() => _instance;

  static const _key = 'message_marks';

  final _edited = <String>{};
  final _pins   = <String, List<String>>{};
  final _stars  = <StarRef>[];
  bool _loaded = false;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = SettingsService().rawString(_key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _edited.addAll((j['e'] as List? ?? const []).cast<String>());
      (j['p'] as Map? ?? const {}).forEach((k, v) {
        _pins[k as String] = (v as List).cast<String>().toList();
      });
      for (final s in (j['s'] as List? ?? const [])) {
        _stars.add(StarRef(s['c'] as String, s['m'] as String));
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    notifyListeners();
    await SettingsService().putString(_key, jsonEncode({
      'e': _edited.toList(),
      'p': _pins,
      's': [for (final s in _stars) {'c': s.conversationId, 'm': s.messageId}],
    }));
  }

  // Edited

  bool isEdited(String messageId) {
    _load();
    return _edited.contains(messageId);
  }

  Future<void> markEdited(String messageId) async {
    _load();
    if (_edited.add(messageId)) await _save();
  }

  // Pinned

  /// Pinned message ids in [conversationId], oldest pin first.
  List<String> pinned(String conversationId) {
    _load();
    return List.unmodifiable(_pins[conversationId] ?? const <String>[]);
  }

  bool isPinned(String conversationId, String messageId) =>
      pinned(conversationId).contains(messageId);

  Future<void> togglePin(String conversationId, String messageId) async {
    _load();
    final list = _pins.putIfAbsent(conversationId, () => <String>[]);
    if (!list.remove(messageId)) list.add(messageId);
    if (list.isEmpty) _pins.remove(conversationId);
    await _save();
  }

  // Starred

  List<StarRef> get starred {
    _load();
    return List.unmodifiable(_stars);
  }

  bool isStarred(String messageId) {
    _load();
    return _stars.any((s) => s.messageId == messageId);
  }

  Future<void> toggleStar(String conversationId, String messageId) async {
    _load();
    final before = _stars.length;
    _stars.removeWhere((s) => s.messageId == messageId);
    if (_stars.length == before) _stars.add(StarRef(conversationId, messageId));
    await _save();
  }
}
