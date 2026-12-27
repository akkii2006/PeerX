import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../crypto/secure_options.dart';
import 'package:path_provider/path_provider.dart';

/// Messages a notification already brought, so the chat shows them the moment
/// the app opens instead of after it connects.
///
/// Only the still end-to-end encrypted message is kept (sender, id, time and
/// ciphertext), never the readable text, and only until the app next opens.
/// The relay still delivers its own copy; the app sees it already has it.
///
/// iPhone: the notification extension writes one keychain item per message
/// (see NotificationService.swift, Inbox). Android: the push handler writes one
/// small file per message.
class NotifiedInbox {
  NotifiedInbox._();

  static const _prefix = 'inbox_';
  static const _maxKept = 300;

  static const _keychain = FlutterSecureStorage(
    aOptions: pxAndroidSecure,
    iOptions: IOSOptions(
      groupId:       'F8WG3W8WKS.com.mistyozai.peerx.shared',
      accountName:   'peerx_shared',
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  /// Replaced in tests.
  static Future<Directory> Function() folder = () async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/notified_inbox');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  };

  static bool _safeId(String id) => RegExp(r'^[\w-]{1,80}$').hasMatch(id);

  /// iPhone: the unread count the notification extension counts up from
  /// while the app is closed.
  static Future<void> saveBadge(int unread) async {
    if (!Platform.isIOS) return;
    try {
      await _keychain.write(key: 'badge', value: '$unread');
    } catch (_) {}
  }

  /// Android push handler: keeps one message.
  static Future<void> add({required String from, required String messageId, required int sentAt, required String payload}) async {
    if (!_safeId(messageId)) return;
    try {
      final d = await folder();
      if (d.listSync().length >= _maxKept) return;
      await File('${d.path}/$messageId.json').writeAsString(jsonEncode({'f': from, 'i': messageId, 's': sentAt, 'p': payload}));
    } catch (_) {}
  }

  /// Everything kept so far, oldest first, and forgets it.
  static Future<List<({String from, String messageId, int sentAt, String payload})>> take() async {
    final raw = <String>[];
    try {
      if (Platform.isIOS) {
        final all = await _keychain.readAll();
        for (final e in all.entries) {
          if (!e.key.startsWith(_prefix)) continue;
          raw.add(e.value);
          await _keychain.delete(key: e.key);
        }
      } else {
        final d = await folder();
        for (final f in d.listSync().whereType<File>()) {
          try {
            raw.add(await f.readAsString());
          } catch (_) {}
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
    final out = <({String from, String messageId, int sentAt, String payload})>[];
    for (final r in raw) {
      try {
        final j = jsonDecode(r) as Map<String, dynamic>;
        final f = j['f'], i = j['i'], s = j['s'], p = j['p'];
        if (f is String && i is String && s is num && p is String && _safeId(i)) {
          out.add((from: f, messageId: i, sentAt: s.toInt(), payload: p));
        }
      } catch (_) {}
    }
    out.sort((a, b) => a.sentAt.compareTo(b.sentAt));
    return out;
  }
}
