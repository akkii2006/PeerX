import 'dart:convert';

/// A line in the chat about a voice call, kept on this phone only. Shown as a
/// small card ("Voice call, 2:31", "Missed call").
const callLogPrefix = '\u000bcall:';

enum CallResult { done, missed, declined, noAnswer, cancelled, busy, failed }

class CallLog {
  final bool       outgoing;
  final CallResult result;
  final int        seconds;
  const CallLog(this.outgoing, this.result, this.seconds);

  String get title {
    switch (result) {
      case CallResult.done:      return outgoing ? 'Outgoing call' : 'Incoming call';
      case CallResult.missed:    return 'Missed call';
      case CallResult.declined:  return outgoing ? 'Call declined' : 'You declined';
      case CallResult.noAnswer:  return 'No answer';
      case CallResult.cancelled: return 'Cancelled call';
      case CallResult.busy:      return 'Line busy';
      case CallResult.failed:    return 'Call failed';
    }
  }

  String? get detail => result == CallResult.done ? formatCallLength(seconds) : null;
}

String formatCallLength(int seconds) {
  final m = seconds ~/ 60, s = seconds % 60;
  if (m >= 60) {
    final h = m ~/ 60;
    return '${h}h ${(m % 60).toString().padLeft(2, '0')}m';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

String callLogMessage(CallLog l) =>
    callLogPrefix + jsonEncode({'o': l.outgoing, 'r': l.result.name, 's': l.seconds});

CallLog? parseCallLog(String? plaintext) {
  if (plaintext == null || !plaintext.startsWith(callLogPrefix)) return null;
  try {
    final j = jsonDecode(plaintext.substring(callLogPrefix.length)) as Map<String, dynamic>;
    final r = CallResult.values.firstWhere((v) => v.name == j['r']);
    return CallLog(j['o'] as bool, r, (j['s'] as int?) ?? 0);
  } catch (_) {
    return null;
  }
}
