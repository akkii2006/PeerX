import 'dart:convert';
import '../settings/settings_service.dart';

/// A PeerX Cloud invite sent as a card in a PeerX chat. It travels end to
/// end encrypted like any message, so the server never learns who got which
/// code.
const cloudInvitePrefix = '\u0016cloud:';

class CloudInvite {
  final String code; // as shown, e.g. 7KQ2-M9XA
  final int quota; // bytes
  const CloudInvite(this.code, this.quota);

  String encode() => '$cloudInvitePrefix${jsonEncode({'c': code, 'q': quota})}';

  static CloudInvite? parse(String? text) {
    if (text == null || !text.startsWith(cloudInvitePrefix)) return null;
    try {
      final j = jsonDecode(text.substring(cloudInvitePrefix.length)) as Map;
      final c = j['c'], q = j['q'];
      if (c is! String || c.length > 16 || q is! num) return null;
      return CloudInvite(c, q.toInt());
    } catch (_) {
      return null;
    }
  }

  static const preview = '☁️ PeerX Cloud invite';
}

/// Shows bytes the way people read them: 512 MB, 5 GB, 2.4 GB.
String cloudSize(int bytes) {
  const gb = 1024 * 1024 * 1024, mb = 1024 * 1024;
  if (bytes >= gb) {
    final v = bytes / gb;
    return '${v >= 10 || v == v.roundToDouble() ? v.round() : v.toStringAsFixed(1)} GB';
  }
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}

/// Invites that came to me in chats, newest first, so Create can offer them.
class ReceivedInvites {
  ReceivedInvites._();
  static const _key = 'cloud_got_invites';

  static List<({String code, int quota, String from, int at})> all() {
    try {
      final l = jsonDecode(SettingsService().rawString(_key) ?? '[]') as List;
      return [
        for (final m in l.cast<Map>())
          (code: m['c'] as String, quota: (m['q'] as num).toInt(), from: m['f'] as String, at: (m['t'] as num).toInt()),
      ]..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      return [];
    }
  }

  /// A chat message arrived: keep it if it is an invite.
  static Future<void> arrived(String from, String text) async {
    final inv = CloudInvite.parse(text);
    if (inv == null) return;
    final l = all().where((x) => x.code != inv.code).toList()
      ..insert(0, (code: inv.code, quota: inv.quota, from: from, at: DateTime.now().millisecondsSinceEpoch));
    await _save(l.take(20).toList());
  }

  /// That code is used or no good any more.
  static Future<void> forget(String code) => _save(all().where((x) => x.code != code).toList());

  static Future<void> _save(List<({String code, int quota, String from, int at})> l) =>
      SettingsService().putString(_key, jsonEncode([for (final x in l) {'c': x.code, 'q': x.quota, 'f': x.from, 't': x.at}]));
}
