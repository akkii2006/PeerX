import 'dart:convert';

/// Signals that travel between two phones as ordinary encrypted messages, so
/// the relay never sees anything but a normal message. The text starts with a
/// control character a person can't type into the chat box.
const controlPrefix = '\u0001peerx:';

String notContactSignal(String droppedMessageId) =>
    '${controlPrefix}not_contact:$droppedMessageId';

/// "I'm typing to you". Sent only while the other person is online, and
/// never queued or retried.
const typingSignal = '${controlPrefix}typing';

bool isTypingSignal(String plaintext) => plaintext == typingSignal;

bool isControlMessage(String plaintext) => plaintext.startsWith(controlPrefix);

/// The dropped message ID if [plaintext] is a "you are not my contact" signal.
String? parseNotContact(String plaintext) {
  const head = '${controlPrefix}not_contact:';
  if (!plaintext.startsWith(head)) return null;
  final id = plaintext.substring(head.length).trim();
  return id.isEmpty ? null : id;
}

// ── Reactions, deleting, and read receipts ───────────────────────────────────
// Each is a small JSON note after the control marker. The ids refer to the
// messages as both phones know them.

class ReactSignal {
  final String  messageId;
  final String  emoji; // empty means "remove my reaction"
  final String? groupId;
  const ReactSignal(this.messageId, this.emoji, this.groupId);
}

String reactSignal({required String messageId, required String emoji, String? groupId}) =>
    '${controlPrefix}react:${jsonEncode({'m': messageId, 'e': emoji, if (groupId != null) 'g': groupId})}';

ReactSignal? parseReact(String s) {
  final j = _json(s, '${controlPrefix}react:');
  if (j == null) return null;
  final m = j['m'], e = j['e'], g = j['g'];
  if (m is! String || m.isEmpty || e is! String || e.runes.length > 16) return null;
  if (e.contains(RegExp(r'[\u0000-\u001F]'))) return null;
  return ReactSignal(m, e, g is String ? g : null);
}

class DeleteSignal {
  final String  messageId;
  final String? groupId;
  const DeleteSignal(this.messageId, this.groupId);
}

String deleteSignal({required String messageId, String? groupId}) =>
    '${controlPrefix}delete:${jsonEncode({'m': messageId, if (groupId != null) 'g': groupId})}';

DeleteSignal? parseDelete(String s) {
  final j = _json(s, '${controlPrefix}delete:');
  if (j == null) return null;
  final m = j['m'], g = j['g'];
  if (m is! String || m.isEmpty) return null;
  return DeleteSignal(m, g is String ? g : null);
}

class EditSignal {
  final String  messageId;
  final String  text; // the new words, without any reply wrapper
  final String? groupId;
  const EditSignal(this.messageId, this.text, this.groupId);
}

String editSignal({required String messageId, required String text, String? groupId}) =>
    '${controlPrefix}edit:${jsonEncode({'m': messageId, 't': text, if (groupId != null) 'g': groupId})}';

EditSignal? parseEdit(String s) {
  final j = _json(s, '${controlPrefix}edit:');
  if (j == null) return null;
  final m = j['m'], t = j['t'], g = j['g'];
  if (m is! String || m.isEmpty || t is! String || t.trim().isEmpty) return null;
  if (t.length > 8000 || t.startsWith(controlPrefix)) return null;
  // The same characters a person can't type must not sneak in as markers.
  if (t.contains(RegExp(r'[\u0000-\u0008]'))) return null;
  return EditSignal(m, t, g is String ? g : null);
}

/// "I've read up to this message" (a message written by the receiver of this
/// note). Marks everything they sent up to then as seen.
String seenSignal(String messageId) =>
    '${controlPrefix}seen:${jsonEncode({'m': messageId})}';

String? parseSeen(String s) {
  final m = _json(s, '${controlPrefix}seen:')?['m'];
  return (m is String && m.isNotEmpty) ? m : null;
}

/// "I was last around at [ms]". Sent as a heartbeat while the app is open and
/// once more when it goes to the background.
String lastSeenSignal(int ms) =>
    '${controlPrefix}lastseen:${jsonEncode({'t': ms})}';

int? parseLastSeen(String s) {
  final t = _json(s, '${controlPrefix}lastseen:')?['t'];
  return (t is int && t > 0) ? t : null;
}

/// Voice call signalling. Each note is one step: offer, answer, ice, end,
/// decline or busy. [id] names the call; [sdp] and [candidate] are the
/// connection details the two phones swap before the audio flows directly.
class CallSignal {
  final String  action;
  final String  id;
  final String? sdp;
  final Map<String, dynamic>? candidate;
  final int?    ts;
  final bool?   video;
  const CallSignal(this.action, this.id, {this.sdp, this.candidate, this.ts, this.video});
}

const _callActions = {'offer', 'answer', 'ice', 'end', 'decline', 'busy', 'reoffer', 'reanswer', 'video'};

String callSignal(
  String action,
  String id, {
  String? sdp,
  Map<String, dynamic>? candidate,
  int? ts,
  bool? video,
}) =>
    '${controlPrefix}call:${jsonEncode({
      'a': action,
      'i': id,
      if (sdp != null) 's': sdp,
      if (candidate != null) 'c': candidate,
      if (ts != null) 't': ts,
      if (video != null) 'v': video,
    })}';

CallSignal? parseCall(String s) {
  final j = _json(s, '${controlPrefix}call:');
  if (j == null) return null;
  final a = j['a'], i = j['i'], sdp = j['s'], c = j['c'], t = j['t'], v = j['v'];
  if (a is! String || !_callActions.contains(a)) return null;
  if (i is! String || i.isEmpty || i.length > 64) return null;
  if (sdp != null && (sdp is! String || sdp.length > 20000)) return null;
  if (a == 'offer' || a == 'answer' || a == 'reoffer' || a == 'reanswer') {
    if (sdp is! String) return null;
  }
  if (a == 'video' && v is! bool) return null;
  if (a == 'ice' && c is! Map) return null;
  return CallSignal(
    a,
    i,
    sdp: sdp as String?,
    candidate: c is Map ? c.cast<String, dynamic>() : null,
    ts: t is int ? t : null,
    video: v is bool ? v : null,
  );
}

/// The group owner's picture for everyone: a small JPEG, base64, with a
/// version so older copies never replace newer ones.
String groupPictureSignal(String groupId, int version, String base64Jpeg) =>
    '${controlPrefix}gpic:${jsonEncode({'g': groupId, 'v': version, 'd': base64Jpeg})}';

({String groupId, int version, String data})? parseGroupPicture(String s) {
  final j = _json(s, '${controlPrefix}gpic:');
  final g = j?['g'], v = j?['v'], d = j?['d'];
  if (g is! String || g.isEmpty || g.length > 64 || v is! int || v <= 0) return null;
  if (d is! String || d.isEmpty || d.length > 400000) return null;
  return (groupId: g, version: v, data: d);
}

/// The answer to an erase request: [requestId] is the request's message id.
String eraseAnswerSignal(String requestId, bool accepted) =>
    '${controlPrefix}erase_ans:${jsonEncode({'m': requestId, 'a': accepted})}';

({String requestId, bool accepted})? parseEraseAnswer(String s) {
  final j = _json(s, '${controlPrefix}erase_ans:');
  final m = j?['m'], a = j?['a'];
  if (m is! String || m.isEmpty || a is! bool) return null;
  return (requestId: m, accepted: a);
}

Map<String, dynamic>? _json(String s, String head) {
  if (!s.startsWith(head)) return null;
  try {
    final v = jsonDecode(s.substring(head.length));
    return v is Map<String, dynamic> ? v : null;
  } catch (_) {
    return null;
  }
}
