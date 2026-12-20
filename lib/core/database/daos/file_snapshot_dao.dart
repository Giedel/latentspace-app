import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/file_snapshots_table.dart';

part 'file_snapshot_dao.g.dart';

@DriftAccessor(tables: [FileSnapshots])
class FileSnapshotDao extends DatabaseAccessor<AppDatabase>
    with _$FileSnapshotDaoMixin {
  FileSnapshotDao(super.db);

  Future<void> insertSnapshot(FileSnapshotsCompanion snapshot) {
    return into(fileSnapshots).insert(snapshot);
  }

  Future<FileSnapshot?> findById(String id) {
    return (select(
      fileSnapshots,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<List<FileSnapshot>> getForTask(String taskId) {
    return (select(fileSnapshots)
          ..where((t) => t.taskId.equals(taskId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.creationOrder),
          ]))
        .get();
  }

  Future<List<FileSnapshot>> getUnrestoredForTask(String taskId) {
    return (select(fileSnapshots)
          ..where((t) => t.taskId.equals(taskId) & t.restoredAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.creationOrder),
          ]))
        .get();
  }

  Future<int> markRestored(String id, DateTime restoredAt) {
    return (update(fileSnapshots)..where((t) => t.id.equals(id))).write(
      FileSnapshotsCompanion(restoredAt: Value(restoredAt)),
    );
  }

  /// Records the expected post-action state used for safe reversal.
  ///
  /// Legacy rows keep null expected fields and must never be reversed
  /// automatically.
  Future<int> setExpectedState(
    String id, {
    required String action,
    required int priorExisted,
    required int expectedExists,
    String? expectedChecksum,
  }) {
    return (update(fileSnapshots)..where((t) => t.id.equals(id))).write(
      FileSnapshotsCompanion(
        action: Value(action),
        priorExisted: Value(priorExisted),
        expectedExists: Value(expectedExists),
        expectedChecksum: Value(expectedChecksum),
      ),
    );
  }

  Future<int> deleteForTask(String taskId) {
    return (delete(fileSnapshots)..where((t) => t.taskId.equals(taskId))).go();
  }

  Future<int> deleteById(String id) {
    return (delete(fileSnapshots)..where((t) => t.id.equals(id))).go();
  }
}
