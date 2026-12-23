import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/memory_tags_table.dart';

part 'memory_tag_dao.g.dart';

/// Persistence access for memory tags.
///
/// Tag normalization and vocabulary policy belong to the Memory service; this
/// DAO only performs typed reads and writes.
@DriftAccessor(tables: [MemoryTags])
class MemoryTagDao extends DatabaseAccessor<AppDatabase>
    with _$MemoryTagDaoMixin {
  MemoryTagDao(super.db);

  Future<void> insertTag(MemoryTagsCompanion tag) =>
      into(memoryTags).insert(tag);

  /// Inserts several tags in one batch. Duplicate keys are ignored.
  Future<void> insertTags(Iterable<MemoryTagsCompanion> tags) => batch(
    (b) => b.insertAll(memoryTags, tags, mode: InsertMode.insertOrIgnore),
  );

  /// Tags of one memory, sorted alphabetically.
  Future<List<String>> getTagsForMemory(String memoryId) async {
    final query = selectOnly(memoryTags)
      ..addColumns([memoryTags.tag])
      ..where(memoryTags.memoryId.equals(memoryId))
      ..orderBy([OrderingTerm.asc(memoryTags.tag)]);
    final rows = await query.get();
    return [for (final row in rows) row.read(memoryTags.tag)!];
  }

  /// Ids of memories carrying [tag], ordered by memory id.
  ///
  /// Soft-deleted memories keep their tags; callers filter them by state.
  /// Backed by `(tag, memory_id)`.
  Future<List<String>> getMemoryIdsForTag(
    String tag, {
    int limit = 200,
    int offset = 0,
  }) async {
    if (limit < 1) {
      throw ArgumentError.value(limit, 'limit', 'Must be at least 1');
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
    final query = selectOnly(memoryTags)
      ..addColumns([memoryTags.memoryId])
      ..where(memoryTags.tag.equals(tag))
      ..orderBy([OrderingTerm.asc(memoryTags.memoryId)])
      ..limit(limit, offset: offset);
    final rows = await query.get();
    return [for (final row in rows) row.read(memoryTags.memoryId)!];
  }

  Future<int> deleteTag(String memoryId, String tag) => (delete(
    memoryTags,
  )..where((t) => t.memoryId.equals(memoryId) & t.tag.equals(tag))).go();

  Future<int> deleteTagsForMemory(String memoryId) =>
      (delete(memoryTags)..where((t) => t.memoryId.equals(memoryId))).go();
}
