// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'chat_prefs_dao.dart';

// ignore_for_file: type=lint
mixin _$ChatPrefsDaoMixin on DatabaseAccessor<AppDatabase> {
  $ChatPrefsTable get chatPrefs => attachedDatabase.chatPrefs;
  ChatPrefsDaoManager get managers => ChatPrefsDaoManager(this);
}

class ChatPrefsDaoManager {
  final _$ChatPrefsDaoMixin _db;
  ChatPrefsDaoManager(this._db);
  $$ChatPrefsTableTableManager get chatPrefs =>
      $$ChatPrefsTableTableManager(_db.attachedDatabase, _db.chatPrefs);
}
