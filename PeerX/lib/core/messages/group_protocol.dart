import 'dart:convert';
import '../relay/control_messages.dart';

// Group chats need no support from the relay. To message a group, a phone
// sends the message to each member separately, encrypted for that member, with
// the group's id inside the encrypted text. Every member keeps the same list
// of who is in the group.

/// A message to a group: the group it belongs to, the one id every member
/// uses for it, and the text (which may itself be a reply).
const groupMessagePrefix = '\u0006grp:';

class GroupMessage {
  final String groupId;
  final String messageId;
  final String text;
  const GroupMessage(this.groupId, this.messageId, this.text);
}

String wrapGroupMessage({required String groupId, required String messageId, required String text}) =>
    groupMessagePrefix + jsonEncode({'g': groupId, 'id': messageId, 't': text});

GroupMessage? parseGroupMessage(String? s) {
  if (s == null || !s.startsWith(groupMessagePrefix)) return null;
  try {
    final j = jsonDecode(s.substring(groupMessagePrefix.length)) as Map<String, dynamic>;
    final g = j['g'], id = j['id'], t = j['t'];
    if (g is! String || !isValidGroupId(g) || id is! String || id.isEmpty || t is! String) return null;
    return GroupMessage(g, id, t);
  } catch (_) {
    return null;
  }
}

final _groupId  = RegExp(r'^[A-Za-z0-9\-]{8,64}$');
final _deviceId = RegExp(r'^[0-9a-f]{32}$');

bool isValidGroupId(String id) => _groupId.hasMatch(id);
bool isValidDeviceId(String id) => _deviceId.hasMatch(id);

const maxGroupMembers = 30;

class GroupMemberInfo {
  final String  deviceId;
  final String  publicKey;
  final String? name;
  const GroupMemberInfo(this.deviceId, this.publicKey, this.name);
}

/// The whole group, sent by its owner whenever it is created or changed.
class GroupDefinition {
  final String groupId;
  final String name;
  final String ownerId;
  final int    version; // goes up with every change, so old copies are ignored
  final List<GroupMemberInfo> members;
  const GroupDefinition({
    required this.groupId,
    required this.name,
    required this.ownerId,
    required this.version,
    required this.members,
  });
}

String groupDefinitionSignal(GroupDefinition d) => '${controlPrefix}gdef:${jsonEncode({
      'g': d.groupId,
      'n': d.name,
      'o': d.ownerId,
      'v': d.version,
      'm': [
        for (final m in d.members)
          {'i': m.deviceId, 'k': m.publicKey, if (m.name != null) 'n': m.name},
      ],
    })}';

GroupDefinition? parseGroupDefinition(String s) {
  const head = '${controlPrefix}gdef:';
  if (!s.startsWith(head)) return null;
  try {
    final j = jsonDecode(s.substring(head.length)) as Map<String, dynamic>;
    final g = j['g'], n = j['n'], o = j['o'], v = j['v'], m = j['m'];
    if (g is! String || !isValidGroupId(g)) return null;
    if (n is! String || n.trim().isEmpty) return null;
    if (o is! String || !isValidDeviceId(o)) return null;
    if (v is! int || v < 1) return null;
    if (m is! List || m.isEmpty || m.length > maxGroupMembers) return null;

    final members = <GroupMemberInfo>[];
    for (final e in m) {
      if (e is! Map<String, dynamic>) return null;
      final i = e['i'], k = e['k'], name = e['n'];
      if (i is! String || !isValidDeviceId(i) || k is! String || k.length < 40 || k.length > 64) return null;
      members.add(GroupMemberInfo(i, k, name is String ? _cleanName(name) : null));
    }
    // The same person listed twice would be a trick.
    if (members.map((e) => e.deviceId).toSet().length != members.length) return null;

    return GroupDefinition(
      groupId: g,
      name: _cleanName(n) ?? 'Group',
      ownerId: o,
      version: v,
      members: members,
    );
  } catch (_) {
    return null;
  }
}

/// "I'm leaving this group."
String groupLeaveSignal(String groupId) =>
    '${controlPrefix}gleave:${jsonEncode({'g': groupId})}';

String? parseGroupLeave(String s) {
  const head = '${controlPrefix}gleave:';
  if (!s.startsWith(head)) return null;
  try {
    final g = (jsonDecode(s.substring(head.length)) as Map<String, dynamic>)['g'];
    return (g is String && isValidGroupId(g)) ? g : null;
  } catch (_) {
    return null;
  }
}

String? _cleanName(String raw) {
  final n = raw.replaceAll(RegExp(r'[\u0000-\u001F]'), '').trim();
  if (n.isEmpty) return null;
  return n.length > 40 ? n.substring(0, 40) : n;
}
