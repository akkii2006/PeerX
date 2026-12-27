import 'package:drift/drift.dart';
import '../database.dart';

part 'contacts_dao.g.dart';

@DriftAccessor(tables: [Contacts])
class ContactsDao extends DatabaseAccessor<AppDatabase> with _$ContactsDaoMixin {
  ContactsDao(super.db);

  // ── Fetch ──────────────────────────────────────────────────────────────────

  Future<List<Contact>> getAllContacts() =>
      (select(contacts)
        ..where((c) => c.status.equals('active'))
        ..orderBy([(c) => OrderingTerm.asc(c.createdAt)]))
      .get();

  /// Contacts we still want presence and key updates for: open chats plus
  /// saved contacts. ('hidden' is the old name for 'saved'.)
  Future<List<Contact>> getHandshakeContacts() =>
      (select(contacts)
        ..where((c) => c.status.isIn(const ['active', 'saved', 'hidden'])))
      .get();

  Future<Contact?> getContact(String deviceId) =>
      (select(contacts)..where((c) => c.deviceId.equals(deviceId)))
      .getSingleOrNull();

  Stream<List<Contact>> watchAllContacts() =>
      (select(contacts)
        ..where((c) => c.status.equals('active'))
        ..orderBy([(c) => OrderingTerm.asc(c.createdAt)]))
      .watch();

  /// Active conversations, most recent activity first.
  Stream<List<Contact>> watchConversations() {
    return customSelect(
      "SELECT c.* FROM contacts c WHERE c.status = 'active' "
      'ORDER BY COALESCE((SELECT MAX(m.sent_at) FROM messages m '
      'WHERE m.conversation_id = c.device_id), c.created_at) DESC',
      readsFrom: {contacts, attachedDatabase.messages},
    ).watch().map((rows) => rows.map((r) => contacts.map(r.data)).toList());
  }

  /// Every contact row, any status. Used to keep the iOS notification
  /// extension's snapshot current.
  Stream<List<Contact>> watchAllRows() => select(contacts).watch();

  /// Everyone you're paired with and haven't removed, whether or not they
  /// have an open chat.
  Stream<List<Contact>> watchContactList() =>
      (select(contacts)
        ..where((c) => c.status.isIn(const ['active', 'saved', 'hidden']))
        ..orderBy([(c) => OrderingTerm.asc(c.createdAt)]))
      .watch();

  // ── Insert ─────────────────────────────────────────────────────────────────

  Future<void> upsertContact(ContactsCompanion contact) =>
      into(contacts).insertOnConflictUpdate(contact);

  // ── Update ─────────────────────────────────────────────────────────────────

  Future<void> updateNickname(String deviceId, String nickname) =>
      (update(contacts)..where((c) => c.deviceId.equals(deviceId)))
      .write(ContactsCompanion(nickname: Value(nickname)));

  Future<void> updatePublicKey(String deviceId, String publicKey) =>
      (update(contacts)..where((c) => c.deviceId.equals(deviceId)))
      .write(ContactsCompanion(publicKey: Value(publicKey)));

  Future<void> setStatus(String deviceId, String status) =>
      (update(contacts)..where((c) => c.deviceId.equals(deviceId)))
      .write(ContactsCompanion(status: Value(status)));

  Future<void> blockContact(String deviceId) =>
      (update(contacts)..where((c) => c.deviceId.equals(deviceId)))
      .write(const ContactsCompanion(status: Value('blocked')));

  // ── Delete ─────────────────────────────────────────────────────────────────

  Future<void> deleteContact(String deviceId) =>
      (delete(contacts)..where((c) => c.deviceId.equals(deviceId))).go();
}