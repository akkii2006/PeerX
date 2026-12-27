import 'package:drift/drift.dart';
import '../database.dart';

part 'calls_dao.g.dart';

@DriftAccessor(tables: [CallRecords])
class CallsDao extends DatabaseAccessor<AppDatabase> with _$CallsDaoMixin {
  CallsDao(super.db);

  Stream<List<CallRecord>> watchRecent({int limit = 200}) =>
      (select(callRecords)
            ..orderBy([(c) => OrderingTerm.desc(c.at)])
            ..limit(limit))
          .watch();

  Future<void> add(CallRecordsCompanion row) =>
      into(callRecords).insert(row, mode: InsertMode.insertOrIgnore);

  Future<void> remove(String id) => (delete(callRecords)..where((c) => c.id.equals(id))).go();

  Future<void> clear() => delete(callRecords).go();

  Future<int> count() async {
    final c = countAll();
    final row = await (selectOnly(callRecords)..addColumns([c])).getSingle();
    return row.read(c) ?? 0;
  }
}
