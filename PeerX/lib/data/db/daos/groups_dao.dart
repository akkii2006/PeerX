import 'package:drift/drift.dart';
import '../database.dart';

part 'groups_dao.g.dart';

/// One row of the chat list: a person or a group, newest activity first.
class ChatEntry {
  final bool   isGroup;
  final String id;
  final int    lastActivity;
  const ChatEntry({required this.isGroup, required this.id, required this.lastActivity});
}

@DriftAccessor(tables: [Groups, GroupMembers, Contacts, Messages])
class GroupsDao extends DatabaseAccessor<AppDatabase> with _$GroupsDaoMixin {
  GroupsDao(super.db);

  // ── Groups ─────────────────────────────────────────────────────────────────

  Future<Group?> getGroup(String id) =>
      (select(groups)..where((g) => g.id.equals(id))).getSingleOrNull();

  Stream<Group?> watchGroup(String id) =>
      (select(groups)..where((g) => g.id.equals(id))).watchSingleOrNull();

  Future<List<Group>> activeGroups() =>
      (select(groups)..where((g) => g.status.equals('active'))).get();

  Future<void> upsertGroup(GroupsCompanion group) =>
      into(groups).insertOnConflictUpdate(group);

  Future<void> setStatus(String id, String status) =>
      (update(groups)..where((g) => g.id.equals(id)))
          .write(GroupsCompanion(status: Value(status)));

  // ── Members ────────────────────────────────────────────────────────────────

  Future<List<GroupMember>> members(String groupId) =>
      (select(groupMembers)..where((m) => m.groupId.equals(groupId))).get();

  Stream<List<GroupMember>> watchMembers(String groupId) =>
      (select(groupMembers)..where((m) => m.groupId.equals(groupId))).watch();

  Future<bool> isMember(String groupId, String deviceId) async {
    final row = await (select(groupMembers)
          ..where((m) => m.groupId.equals(groupId) & m.deviceId.equals(deviceId)))
        .getSingleOrNull();
    return row != null;
  }

  /// Replaces the member list in one step.
  Future<void> replaceMembers(String groupId, List<GroupMembersCompanion> members) =>
      transaction(() async {
        await (delete(groupMembers)..where((m) => m.groupId.equals(groupId))).go();
        for (final m in members) {
          await into(groupMembers).insertOnConflictUpdate(m);
        }
      });

  Future<void> removeMember(String groupId, String deviceId) =>
      (delete(groupMembers)
            ..where((m) => m.groupId.equals(groupId) & m.deviceId.equals(deviceId)))
          .go();

  /// A key for someone who is in one of our groups, for reading their group
  /// messages when they aren't one of our contacts.
  Future<String?> keyForMember(String deviceId) async {
    final row = await (select(groupMembers)..where((m) => m.deviceId.equals(deviceId)))
        .get()
        .then((l) => l.isEmpty ? null : l.first);
    return row?.publicKey;
  }

  /// The name a group's owner gave this person, if they're in any group.
  Future<String?> nameForMember(String deviceId) async {
    final rows = await (select(groupMembers)
          ..where((m) => m.deviceId.equals(deviceId) & m.name.isNotNull()))
        .get();
    return rows.isEmpty ? null : rows.first.name;
  }

  Future<void> deleteGroup(String id) async {
    await (delete(groupMembers)..where((m) => m.groupId.equals(id))).go();
    await (delete(groups)..where((g) => g.id.equals(id))).go();
  }

  // ── The chat list ──────────────────────────────────────────────────────────

  /// People with an open chat and groups you're in, most recent first.
  Stream<List<ChatEntry>> watchChatList() {
    return customSelect(
      "SELECT 'c' AS kind, c.device_id AS id, "
      '  COALESCE((SELECT MAX(m.sent_at) FROM messages m WHERE m.conversation_id = c.device_id), c.created_at) AS at '
      "FROM contacts c WHERE c.status = 'active' "
      'UNION ALL '
      "SELECT 'g' AS kind, g.id AS id, "
      '  COALESCE((SELECT MAX(m.sent_at) FROM messages m WHERE m.conversation_id = g.id), g.created_at) AS at '
      "FROM groups g WHERE g.status = 'active' "
      'ORDER BY at DESC',
      readsFrom: {contacts, groups, attachedDatabase.messages},
    ).watch().map((rows) => rows
        .map((r) => ChatEntry(
              isGroup:      r.read<String>('kind') == 'g',
              id:           r.read<String>('id'),
              lastActivity: r.read<int>('at'),
            ))
        .toList());
  }
}
