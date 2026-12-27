import 'dart:convert';

/// A line in a group chat about the group itself: someone joined or left, the
/// name or picture changed. Kept on each phone, not sent as a message.
const groupEventPrefix = '\u000c';

enum GroupEventKind { created, added, removed, left, renamed, picture, youAdded, youRemoved, youLeft, note }

class GroupEvent {
  final GroupEventKind kind;
  final String name; // who it is about, or the new group name
  const GroupEvent(this.kind, this.name);

  String get text {
    switch (kind) {
      case GroupEventKind.created:    return 'Group created';
      case GroupEventKind.added:      return '$name was added';
      case GroupEventKind.removed:    return '$name was removed';
      case GroupEventKind.left:       return '$name left';
      case GroupEventKind.renamed:    return 'Group renamed to "$name"';
      case GroupEventKind.picture:    return 'Group picture changed';
      case GroupEventKind.youAdded:   return 'You were added to the group';
      case GroupEventKind.youRemoved: return 'You were removed from the group';
      case GroupEventKind.youLeft:    return 'You left';
      case GroupEventKind.note:       return name;
    }
  }
}

String groupEventMessage(GroupEvent e) =>
    groupEventPrefix + jsonEncode({'k': e.kind.name, 'n': e.name});

GroupEvent? parseGroupEvent(String? plaintext) {
  if (plaintext == null || !plaintext.startsWith(groupEventPrefix)) return null;
  try {
    final j = jsonDecode(plaintext.substring(groupEventPrefix.length)) as Map<String, dynamic>;
    final kind = GroupEventKind.values.firstWhere((k) => k.name == j['k']);
    return GroupEvent(kind, (j['n'] as String?) ?? '');
  } catch (_) {
    return null;
  }
}
