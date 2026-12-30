import 'package:drift/drift.dart';

import '../app_database.dart';
import '../converters/utc_epoch_millis_converter.dart';
import '../tables/schedule_events_table.dart';

part 'schedule_event_dao.g.dart';

/// Persistence access for schedule events.
///
/// Recurrence expansion, overlap policy, and time-zone handling belong to the
/// Scheduling domain service; this DAO only performs typed reads and writes.
@DriftAccessor(tables: [ScheduleEvents])
class ScheduleEventDao extends DatabaseAccessor<AppDatabase>
    with _$ScheduleEventDaoMixin {
  ScheduleEventDao(super.db);

  /// Deterministic ordering: soonest start first, then id.
  List<OrderingTerm Function($ScheduleEventsTable)> get _soonestFirst => [
    (t) => OrderingTerm.asc(t.startAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  Future<void> insertEvent(ScheduleEventsCompanion event) =>
      into(scheduleEvents).insert(event);

  /// Returns the event regardless of its soft-delete state, or null.
  Future<ScheduleEvent?> findById(String id) =>
      (select(scheduleEvents)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<ScheduleEvent>> getActiveEvents({int? limit}) {
    final query = select(scheduleEvents)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Active events that start at or after [from].
  Future<List<ScheduleEvent>> getUpcomingEvents(DateTime from, {int? limit}) {
    final query = select(scheduleEvents)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.startAt.isBiggerOrEqualValue(toUtcEpochMillis(from)),
      )
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Active events overlapping the half-open range [from, to).
  Future<List<ScheduleEvent>> getEventsInRange(
    DateTime from,
    DateTime to, {
    int? limit,
  }) {
    final query = select(scheduleEvents)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.startAt.isSmallerThanValue(toUtcEpochMillis(to)) &
            t.endAt.isBiggerThanValue(toUtcEpochMillis(from)),
      )
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Active events that are in progress at [from] or start in [from, to).
  ///
  /// An event is in progress when it started before [from] but ends after it;
  /// finished events (ending at or before [from]) are excluded, and an event
  /// starting exactly at [from] is included even when it has no duration.
  Future<List<ScheduleEvent>> getAgendaEvents(DateTime from, DateTime to) {
    final fromMillis = toUtcEpochMillis(from);
    final query = select(scheduleEvents)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.startAt.isSmallerThanValue(toUtcEpochMillis(to)) &
            (t.startAt.isBiggerOrEqualValue(fromMillis) |
                t.endAt.isBiggerThanValue(fromMillis)),
      )
      ..orderBy(_soonestFirst);
    return query.get();
  }

  /// Active events that carry a recurrence rule.
  Future<List<ScheduleEvent>> getRecurringEvents({int? limit}) {
    final query = select(scheduleEvents)
      ..where((t) => t.deletedAt.isNull() & t.recurrenceRule.isNotNull())
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  Future<List<ScheduleEvent>> getDeletedEvents({int? limit}) {
    final query = select(scheduleEvents)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Updates an existing event and always writes [updatedAt].
  ///
  /// Returns the number of affected rows; an unknown id writes nothing. An end
  /// before the start is rejected by the table constraint.
  Future<int> updateEvent(
    String id, {
    Value<String> title = const Value.absent(),
    Value<String?> description = const Value.absent(),
    Value<String?> location = const Value.absent(),
    Value<DateTime> startAt = const Value.absent(),
    Value<DateTime> endAt = const Value.absent(),
    Value<String?> recurrenceRule = const Value.absent(),
    Value<bool> allDay = const Value.absent(),
    Value<String?> color = const Value.absent(),
    required DateTime updatedAt,
  }) {
    return (update(scheduleEvents)..where((t) => t.id.equals(id))).write(
      ScheduleEventsCompanion(
        title: title,
        description: description,
        location: location,
        startAt: startAt,
        endAt: endAt,
        recurrenceRule: recurrenceRule,
        allDay: allDay,
        color: color,
        updatedAt: Value(updatedAt),
      ),
    );
  }

  /// Marks an active event deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteEvent(String id, {required DateTime deletedAt}) {
    return (update(
      scheduleEvents,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      ScheduleEventsCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteEvent(String id) => (delete(
    scheduleEvents,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();

  /// Clears the soft-delete marker. Returns 0 when the event is missing or
  /// already active.
  Future<int> restoreEvent(String id, {required DateTime updatedAt}) {
    return (update(
      scheduleEvents,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      ScheduleEventsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(updatedAt),
      ),
    );
  }
}
