import 'package:flutter/cupertino.dart';
import '../../core/chats/chat_actions.dart';
import '../../design/widgets/overlays.dart';

/// Mute for an hour, 8 hours, a week, or until turned back on.
Future<void> showMuteOptions(BuildContext context, String id) {
  final muted = ChatActions.isMuted(id);
  int at(Duration d) => DateTime.now().add(d).millisecondsSinceEpoch;
  return showActions(context, title: 'Mute notifications', actions: [
    PxAction('For 1 hour', () => ChatActions.mute(id, at(const Duration(hours: 1))), icon: CupertinoIcons.moon),
    PxAction('For 8 hours', () => ChatActions.mute(id, at(const Duration(hours: 8))), icon: CupertinoIcons.moon),
    PxAction('For 1 week', () => ChatActions.mute(id, at(const Duration(days: 7))), icon: CupertinoIcons.moon),
    PxAction('Until I turn it back on', () => ChatActions.mute(id, -1), icon: CupertinoIcons.bell_slash),
    if (muted) PxAction('Unmute', () => ChatActions.mute(id, null), icon: CupertinoIcons.bell),
  ]);
}

String muteLabel(String id, int? until) {
  if (until == null) return 'Off';
  if (until == -1) return 'On';
  final d = DateTime.fromMillisecondsSinceEpoch(until);
  final left = d.difference(DateTime.now());
  if (left.inHours >= 24) return '${left.inDays} d';
  if (left.inMinutes >= 60) return '${left.inHours} h';
  return '${left.inMinutes.clamp(1, 59)} min';
}
