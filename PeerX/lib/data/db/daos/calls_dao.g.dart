// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'calls_dao.dart';

// ignore_for_file: type=lint
mixin _$CallsDaoMixin on DatabaseAccessor<AppDatabase> {
  $CallRecordsTable get callRecords => attachedDatabase.callRecords;
  CallsDaoManager get managers => CallsDaoManager(this);
}

class CallsDaoManager {
  final _$CallsDaoMixin _db;
  CallsDaoManager(this._db);
  $$CallRecordsTableTableManager get callRecords =>
      $$CallRecordsTableTableManager(_db.attachedDatabase, _db.callRecords);
}
