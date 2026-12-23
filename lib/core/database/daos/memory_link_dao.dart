import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/memory_links_table.dart';

part 'memory_link_dao.g.dart';

/// Persistence access for memory links.
///
/// Link policy and target validation belong to the Memory service; this DAO
/// only performs typed reads and writes.
@DriftAccessor(tables: [MemoryLinks])
class MemoryLinkDao extends DatabaseAccessor<AppDatabase>
    with _$MemoryLinkDaoMixin {
  MemoryLinkDao(super.db);

  Future<void> insertLink(MemoryLinksCompanion link) =>
      into(memoryLinks).insert(link);

  Future<MemoryLink?> findById(String id) =>
      (select(memoryLinks)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Links of one memory, ordered by id.
  Future<List<MemoryLink>> getLinksForMemory(String memoryId) =>
      (select(memoryLinks)
            ..where((t) => t.memoryId.equals(memoryId))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();

  /// Links pointing at one target, ordered by memory id. Backed by
  /// `(target_type, target_id)`.
  Future<List<MemoryLink>> getLinksToTarget({
    required String targetType,
    required String targetId,
    int limit = 200,
    int offset = 0,
  }) {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be at least 1');
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
    return (select(memoryLinks)
          ..where(
            (t) =>
                t.targetType.equals(targetType) & t.targetId.equals(targetId),
          )
          ..orderBy([
            (t) => OrderingTerm.asc(t.memoryId),
            (t) => OrderingTerm.asc(t.id),
          ])
          ..limit(limit, offset: offset))
        .get();
  }

  Future<int> deleteLink(String id) =>
      (delete(memoryLinks)..where((t) => t.id.equals(id))).go();

  Future<int> deleteLinksForMemory(String memoryId) =>
      (delete(memoryLinks)..where((t) => t.memoryId.equals(memoryId))).go();
}
