import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/memory_events_table.dart';

part 'memory_event_dao.g.dart';

/// Persistence access for the memory audit trail.
///
/// Events are append-only. Deciding which event to record belongs to the
/// Memory service; this DAO only performs typed reads and writes.
@DriftAccessor(tables: [MemoryEvents])
class MemoryEventDao extends DatabaseAccessor<AppDatabase>
    with _$MemoryEventDaoMixin {
  MemoryEventDao(super.db);

  /// Page size used when a caller does not ask for one.
  static const int defaultLimit = 50;

  /// Largest page a caller may ask for.
  static const int maxLimit = 200;

  Future<void> insertEvent(MemoryEventsCompanion event) =>
      into(memoryEvents).insert(event);

  /// Events of one memory, newest first, then id.
  Future<List<MemoryEvent>> getEventsForMemory(
    String memoryId, {
    int limit = defaultLimit,
    int offset = 0,
  }) {
    if (limit < 1 || limit > maxLimit) {
      throw ArgumentError.value(
        limit,
        'limit',
        'Must be between 1 and $maxLimit',
      );
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
    return (select(memoryEvents)
          ..where((t) => t.memoryId.equals(memoryId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.at),
            (t) => OrderingTerm.asc(t.id),
          ])
          ..limit(limit, offset: offset))
        .get();
  }
}
