import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'daos/contacts_dao.dart';
import 'daos/groups_dao.dart';
import 'daos/messages_dao.dart';
import 'daos/reactions_dao.dart';
import 'daos/requests_dao.dart';

part 'database.g.dart';

// ── Tables ───────────────────────────────────────────────────────────────────

class Contacts extends Table {
  TextColumn get deviceId   => text()();
  TextColumn get nickname   => text().nullable()();
  TextColumn get publicKey  => text()();
  TextColumn get status     => text().withDefault(const Constant('active'))(); // active | blocked
  IntColumn  get createdAt  => integer()();

  @override
  Set<Column> get primaryKey => {deviceId};
}

class Messages extends Table {
  IntColumn  get id             => integer().autoIncrement()();
  TextColumn get conversationId => text()(); // the other peer's deviceId
  TextColumn get fromId         => text()();
  TextColumn get ciphertext     => text()();
  TextColumn get plaintext      => text().nullable()(); // decrypted locally
  IntColumn  get sentAt         => integer()();
  BoolColumn get delivered      => boolean().withDefault(const Constant(false))();
  BoolColumn get read           => boolean().withDefault(const Constant(false))();
  TextColumn get messageId      => text().unique()(); // relay message ID
  BoolColumn get isQueued       => boolean().withDefault(const Constant(false))();

  /// When the other person saw this message (only for messages I sent).
  IntColumn  get seenAt         => integer().nullable()();
}

/// One emoji from one person on one message.
class Reactions extends Table {
  TextColumn get messageId => text()();
  TextColumn get reactorId => text()();
  TextColumn get emoji     => text()();
  IntColumn  get at        => integer()();

  @override
  Set<Column> get primaryKey => {messageId, reactorId};
}

/// A group chat. Messages use the group's id as their conversationId.
class Groups extends Table {
  TextColumn get id        => text()();
  TextColumn get name      => text()();
  TextColumn get ownerId   => text()();
  IntColumn  get createdAt => integer()();
  IntColumn  get version   => integer().withDefault(const Constant(1))();
  TextColumn get status    => text().withDefault(const Constant('active'))(); // active | left

  @override
  Set<Column> get primaryKey => {id};
}

/// Who is in a group, with the public key to encrypt to them.
class GroupMembers extends Table {
  TextColumn get groupId   => text()();
  TextColumn get deviceId  => text()();
  TextColumn get publicKey => text()();
  TextColumn get name      => text().nullable()();

  @override
  Set<Column> get primaryKey => {groupId, deviceId};
}

class PeerRequests extends Table {
  TextColumn get id           => text()();
  TextColumn get fromDeviceId => text()();
  IntColumn  get receivedAt   => integer()();
  TextColumn get status       => text().withDefault(const Constant('pending'))(); // pending | accepted | rejected | blocked

  @override
  Set<Column> get primaryKey => {id};
}

// ── Database ─────────────────────────────────────────────────────────────────

@DriftDatabase(
  tables: [Contacts, Messages, PeerRequests, Reactions, Groups, GroupMembers],
  daos:   [ContactsDao, MessagesDao, RequestsDao, ReactionsDao, GroupsDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// For tests: run against an in-memory database.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // Version 2: seen ticks, reactions and groups. Nothing existing is
          // touched; it only adds.
          if (from < 2) {
            await m.addColumn(messages, messages.seenAt);
            await m.createTable(reactions);
            await m.createTable(groups);
            await m.createTable(groupMembers);
          }
        },
      );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'peerx_db');
  }
}

// Singleton
AppDatabase? _db;

/// For tests: use a given database instead of the on-disk one.
void useDatabaseForTesting(AppDatabase? db) => _db = db;
AppDatabase get database => _db ??= AppDatabase();