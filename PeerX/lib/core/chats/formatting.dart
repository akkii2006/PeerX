import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import '../attachments/attachment.dart';
import '../messages/call_log.dart';
import '../messages/reply.dart';
import '../settings/app_prefs.dart';

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// The time of a message, in the 12 or 24-hour style you chose.
String clockTime(BuildContext context, int ms) => AppPrefs.instance.formatClock(DateTime.fromMillisecondsSinceEpoch(ms));

/// The short time for a chat list row: today's time, "Yesterday", a weekday
/// in the last week, or a date.
String listTime(BuildContext context, int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (sameDay(d, now)) return clockTime(context, ms);
  if (sameDay(d, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  if (now.difference(d).inDays < 7) return DateFormat('EEEE').format(d);
  return DateFormat(d.year == now.year ? 'd MMM' : 'd/M/yy').format(d);
}

/// The label for a day separator in a chat.
String dayLabel(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (AppPrefs.instance.b('absoluteDates')) return DateFormat(d.year == now.year ? 'EEE d MMM' : 'd MMM yyyy').format(d);
  if (sameDay(d, now)) return 'Today';
  if (sameDay(d, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  if (now.difference(d).inDays < 7) return DateFormat('EEEE').format(d);
  return DateFormat(d.year == now.year ? 'EEE d MMM' : 'd MMM yyyy').format(d);
}

/// What a message looks like as one line in a list, with a little
/// description for photos, voice notes and calls.
String previewLine(String? plaintext) {
  final att = AttachmentInfo.fromRef(plaintext);
  if (att != null) {
    switch (att.kind) {
      case 'image':
        return 'Photo';
      case 'video':
        return 'Video';
      case 'audio':
        return 'Voice message';
      default:
        return att.name;
    }
  }
  final call = parseCallLog(plaintext);
  if (call != null) return call.title;
  return messagePreview(plaintext).replaceAll(RegExp(r'\s+'), ' ').trim();
}


/// The name as shown in lists and headers: first name only if chosen.
String shortName(String name) {
  if (!AppPrefs.instance.b('firstNameOnly')) return name;
  final first = name.trim().split(RegExp(r'\s+')).first;
  return first.isEmpty ? name : first;
}
