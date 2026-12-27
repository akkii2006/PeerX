import 'dart:convert';
import '../relay/control_messages.dart';
import 'pay_protocol.dart';

// Most notes between phones are silent. These few are worth a notification:
// an answer to a payment request, a nudge, and a PeerX Split change that
// involves you (the sender marks those with "nt").

const _nudge = '${controlPrefix}sxn:';
const _split = '${controlPrefix}sx:';

const _game = '${controlPrefix}gma:';

bool wantsAlert(String t) =>
    t.startsWith(_game) || t.startsWith(_nudge) || (t.startsWith(_split) && t.contains('"nt":true'));

/// What the notification says, and the group it belongs to (if any). The
/// title is the sender's name, or the group's name when [groupId] is set.
({String body, String? groupId})? controlAlert(String t) {
  try {
    if (t.startsWith(_game)) {
      final g = (jsonDecode(t.substring(_game.length)) as Map<String, dynamic>)['g'] as String? ?? 'a game';
      return (body: 'Waiting for you in ${g.length > 30 ? g.substring(0, 30) : g}', groupId: null);
    }
    if (t.startsWith(_nudge)) {
      final j = jsonDecode(t.substring(_nudge.length)) as Map<String, dynamic>;
      final a = (j['a'] as num).toInt();
      final w = (j['w'] as String?) ?? '';
      return (body: 'Nudge: you owe ${rupees(a)}${w.isEmpty ? '' : ' for $w'}', groupId: null);
    }
    if (t.startsWith(_split) && t.contains('"nt":true')) {
      final j = jsonDecode(t.substring(_split.length)) as Map<String, dynamic>;
      final g = j['g'] as String?;
      switch (j['k']) {
        case 'x':
          final e = j['e'] as Map<String, dynamic>;
          if (e['d'] == true) return null;
          return (body: 'PeerX Split: added "${e['t']}" ${rupees((e['a'] as num).toInt())}', groupId: g);
        case 's':
          final s = j['s'] as Map<String, dynamic>;
          if (s['d'] == true) return null;
          return (body: 'PeerX Split: recorded a payment of ${rupees((s['a'] as num).toInt())}', groupId: g);
      }
    }
  } catch (_) {}
  return null;
}
