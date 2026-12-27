import 'package:intl/intl.dart';

/// "last seen today at 14:05", "last seen yesterday at 09:30" or
/// "last seen 3 Mar at 18:12". [now] is injectable for tests.
String formatLastSeen(DateTime when, {DateTime? now}) {
  final n        = now ?? DateTime.now();
  final today    = DateTime(n.year, n.month, n.day);
  final thatDay  = DateTime(when.year, when.month, when.day);
  final days     = today.difference(thatDay).inDays;
  final time     = DateFormat('HH:mm').format(when);
  if (days <= 0) return 'last seen today at $time';
  if (days == 1) return 'last seen yesterday at $time';
  return 'last seen ${DateFormat('d MMM').format(when)} at $time';
}
