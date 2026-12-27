// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reactions_dao.dart';

// ignore_for_file: type=lint
mixin _$ReactionsDaoMixin on DatabaseAccessor<AppDatabase> {
  $ReactionsTable get reactions => attachedDatabase.reactions;
  $MessagesTable get messages => attachedDatabase.messages;
  ReactionsDaoManager get managers => ReactionsDaoManager(this);
}

class ReactionsDaoManager {
  final _$ReactionsDaoMixin _db;
  ReactionsDaoManager(this._db);
  $$ReactionsTableTableManager get reactions =>
      $$ReactionsTableTableManager(_db.attachedDatabase, _db.reactions);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db.attachedDatabase, _db.messages);
}
