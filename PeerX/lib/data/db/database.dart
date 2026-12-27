import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'daos/contacts_dao.dart';
import 'daos/groups_dao.dart';
import 'daos/messages_dao.dart';
import 'daos/reactions_dao.dart';
import 'daos/requests_dao.dart';
import 'daos/chat_prefs_dao.dart';
import 'daos/calls_dao.dart';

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

/// Per-chat settings and personalisation, for a contact or a group. Every
/// column has a default, so a chat with no row behaves as before. All of it
/// stays on this phone.
class ChatPrefs extends Table {
  TextColumn get conversationId => text()();
  BoolColumn get pinned         => boolean().withDefault(const Constant(false))();
  IntColumn  get pinnedAt       => integer().nullable()();
  BoolColumn get archived       => boolean().withDefault(const Constant(false))();
  BoolColumn get favourite      => boolean().withDefault(const Constant(false))();
  BoolColumn get hidden         => boolean().withDefault(const Constant(false))();
  BoolColumn get locked         => boolean().withDefault(const Constant(false))();
  BoolColumn get alwaysNotify   => boolean().withDefault(const Constant(false))();
  TextColumn get draft          => text().nullable()(); // encrypted like message text
  IntColumn  get disappearSecs  => integer().withDefault(const Constant(0))();
  TextColumn get wallpaper      => text().nullable()(); // 'g:<id>' | 'l:<id>' | 'p:<file>' | 'c:<argb>'
  IntColumn  get bubbleColor    => integer().nullable()();
  TextColumn get quickEmoji     => text().nullable()();
  IntColumn  get contactColor   => integer().nullable()();
  TextColumn get notes          => text().nullable()(); // encrypted like message text
  TextColumn get sound          => text().nullable()();
  TextColumn get vibration      => text().nullable()();
  TextColumn get ringtone       => text().nullable()();
  BoolColumn get hideLastSeen   => boolean().withDefault(const Constant(false))();
  BoolColumn get noReadReceipts => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {conversationId};
}

/// One row per voice or video call, for the Calls tab.
class CallRecords extends Table {
  TextColumn get id       => text()(); // call id plus side, same as the chat line
  TextColumn get peerId   => text()();
  BoolColumn get outgoing => boolean()();
  TextColumn get result   => text()(); // CallResult name
  IntColumn  get seconds  => integer().withDefault(const Constant(0))();
  BoolColumn get video    => boolean().withDefault(const Constant(false))();
  IntColumn  get at       => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

// ── Database ─────────────────────────────────────────────────────────────────

@DriftDatabase(
  tables: [Contacts, Messages, PeerRequests, Reactions, Groups, GroupMembers, ChatPrefs, CallRecords],
  daos:   [ContactsDao, MessagesDao, RequestsDao, ReactionsDao, GroupsDao, ChatPrefsDao, CallsDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// For tests: run against an in-memory database.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _indexes();
        },
        onUpgrade: (m, from, to) async {
          // Version 2: seen ticks, reactions and groups. Nothing existing is
          // touched; it only adds.
          if (from < 2) {
            await m.addColumn(messages, messages.seenAt);
            await m.createTable(reactions);
            await m.createTable(groups);
            await m.createTable(groupMembers);
          }
          // Version 3: per-chat settings and call history. Adds only.
          if (from < 3) {
            await m.createTable(chatPrefs);
            await m.createTable(callRecords);
            await _indexes();
          }
        },
      );

  /// Opening a chat and building the chat list read messages by
  /// conversation and time; this keeps both fast as history grows.
  Future<void> _indexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_messages_conv_time ON messages (conversation_id, sent_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_calls_at ON call_records (at)',
    );
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'peerx_db');
  }
}

// Singleton
AppDatabase? _db;

/// For tests: use a given database instead of the on-disk one.
void useDatabaseForTesting(AppDatabase? db) => _db = db;
AppDatabase get database => _db ??= AppDatabase();