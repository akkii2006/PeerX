import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/db/database.dart';
import '../identity/identity_service.dart';
import '../settings/settings_service.dart';

/// Names and colours for people, cached so lists never look a name up on
/// every frame. A nickname you set wins, then the name they announced, then a
/// group's name for them, then the start of their ID.
class People extends ChangeNotifier {
  People._();
  static final People instance = People._();

  final _names = <String, String>{};
  final _contacts = <String, Contact>{};
  final _prefs = <String, ChatPref>{};
  final _memberNames = <String, String>{};
  StreamSubscription? _c, _p, _g;

  void start() {
    _c ??= database.contactsDao.watchAllRows().listen((rows) {
      _contacts
        ..clear()
        ..addEntries(rows.map((r) => MapEntry(r.deviceId, r)));
      _names.clear();
      notifyListeners();
    });
    _p ??= database.chatPrefsDao.watchAll().listen((rows) {
      _prefs
        ..clear()
        ..addEntries(rows.map((r) => MapEntry(r.conversationId, r)));
      notifyListeners();
    });
    _g ??= database.select(database.groupMembers).watch().listen((rows) {
      _memberNames.clear();
      for (final r in rows) {
        if (r.name != null && r.name!.isNotEmpty) _memberNames[r.deviceId] = r.name!;
      }
      _names.clear();
      notifyListeners();
    });
  }

  /// A name someone announced changed: forget the cached labels.
  void refreshNames() {
    _names.clear();
    notifyListeners();
  }

  Contact? contact(String id) => _contacts[id];
  ChatPref? prefs(String conversationId) => _prefs[conversationId];

  String nameOf(String id) {
    if (id == IdentityService().deviceId) return 'You';
    return _names.putIfAbsent(id, () {
      final c = _contacts[id];
      if (c?.nickname?.isNotEmpty == true) return c!.nickname!;
      final announced = SettingsService().peerName(id);
      if (announced != null && announced.isNotEmpty) return announced;
      final m = _memberNames[id];
      if (m != null) return m;
      return id.length >= 8 ? id.substring(0, 8).toUpperCase() : id;
    });
  }

  static const palette = <Color>[
    Color(0xFF3D7BFF), Color(0xFF5E5CE6), Color(0xFFAF52DE), Color(0xFFFF375F),
    Color(0xFFFF9F0A), Color(0xFF34C759), Color(0xFF30B0C7), Color(0xFFFF6B3D),
  ];

  /// The colour that stands for someone across the app.
  Color colorOf(String id) {
    final custom = _prefs[id]?.contactColor;
    if (custom != null) return Color(custom);
    var h = 0;
    for (final u in id.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return palette[h % palette.length];
  }
}
