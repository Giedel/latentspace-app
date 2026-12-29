import 'package:drift/drift.dart';

import '../app_database.dart';
import '../converters/utc_epoch_millis_converter.dart';
import '../tables/reminders_table.dart';

part 'reminder_dao.g.dart';

/// Persistence access for reminders.
///
/// Notification scheduling, snoozing, and delivery policy belong to the
/// Scheduling or notification service; this DAO only performs typed reads and
/// writes. Delivery is owned here because it must be a single conditional
/// write: [markDelivered] never delivers the same reminder twice.
@DriftAccessor(tables: [Reminders])
class ReminderDao extends DatabaseAccessor<AppDatabase>
    with _$ReminderDaoMixin {
  ReminderDao(super.db);

  /// Deterministic ordering: soonest trigger first, then id.
  List<OrderingTerm Function($RemindersTable)> get _soonestFirst => [
    (t) => OrderingTerm.asc(t.triggerAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  Future<void> insertReminder(RemindersCompanion reminder) =>
      into(reminders).insert(reminder);

  /// Returns the reminder regardless of its delivery or soft-delete state.
  Future<Reminder?> findById(String id) =>
      (select(reminders)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Undelivered, active reminders.
  Future<List<Reminder>> getPendingReminders({int? limit}) {
    final query = select(reminders)
      ..where((t) => t.deletedAt.isNull() & t.deliveredAt.isNull())
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Undelivered, active reminders that trigger at or after [from].
  ///
  /// [afterTriggerAt] and [afterId] continue a previous page: only rows after
  /// that `(triggerAt, id)` cursor in the listing order are returned. Pass the
  /// trigger and id of the last row of the previous page. Both must be given
  /// together.
  Future<List<Reminder>> getUpcomingReminders(
    DateTime from, {
    int? limit,
    DateTime? afterTriggerAt,
    String? afterId,
  }) {
    final query = select(reminders)
      ..where((t) {
        var condition =
            t.deletedAt.isNull() &
            t.deliveredAt.isNull() &
            t.triggerAt.isBiggerOrEqualValue(toUtcEpochMillis(from));
        if (afterTriggerAt != null && afterId != null) {
          condition = condition & _after(t, afterTriggerAt, afterId);
        }
        return condition;
      })
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Undelivered, active reminders that are due at or before [now].
  ///
  /// This is the work list for the delivery path; each entry must be delivered
  /// through [markDelivered]. [afterTriggerAt] and [afterId] page through a
  /// long work list exactly like [getUpcomingReminders].
  Future<List<Reminder>> getDueReminders(
    DateTime now, {
    int? limit,
    DateTime? afterTriggerAt,
    String? afterId,
  }) {
    final query = select(reminders)
      ..where((t) {
        var condition =
            t.deletedAt.isNull() &
            t.deliveredAt.isNull() &
            t.triggerAt.isSmallerOrEqualValue(toUtcEpochMillis(now));
        if (afterTriggerAt != null && afterId != null) {
          condition = condition & _after(t, afterTriggerAt, afterId);
        }
        return condition;
      })
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Matches rows after the `(triggerAt, id)` cursor in [_soonestFirst] order.
  Expression<bool> _after($RemindersTable t, DateTime triggerAt, String id) {
    final millis = toUtcEpochMillis(triggerAt);
    return t.triggerAt.isBiggerThanValue(millis) |
        (t.triggerAt.equals(millis) & t.id.isBiggerThanValue(id));
  }

  Future<List<Reminder>> getDeliveredReminders({int? limit}) {
    final query = select(reminders)
      ..where((t) => t.deletedAt.isNull() & t.deliveredAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deliveredAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  Future<List<Reminder>> getDeletedReminders({int? limit}) {
    final query = select(reminders)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Non-deleted reminders linked to [eventId], delivered or not.
  Future<List<Reminder>> getRemindersForEvent(String eventId, {int? limit}) {
    final query = select(reminders)
      ..where((t) => t.deletedAt.isNull() & t.eventId.equals(eventId))
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Non-deleted reminders linked to [todoId], delivered or not.
  Future<List<Reminder>> getRemindersForTodo(String todoId, {int? limit}) {
    final query = select(reminders)
      ..where((t) => t.deletedAt.isNull() & t.todoId.equals(todoId))
      ..orderBy(_soonestFirst);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Updates an existing reminder and always writes [updatedAt].
  ///
  /// Delivery state is intentionally not editable here; only [markDelivered]
  /// changes it. Returns the number of affected rows.
  Future<int> updateReminder(
    String id, {
    Value<String?> title = const Value.absent(),
    Value<DateTime> triggerAt = const Value.absent(),
    Value<String?> eventId = const Value.absent(),
    Value<String?> todoId = const Value.absent(),
    required DateTime updatedAt,
  }) {
    return (update(reminders)..where((t) => t.id.equals(id))).write(
      RemindersCompanion(
        title: title,
        triggerAt: triggerAt,
        eventId: eventId,
        todoId: todoId,
        updatedAt: Value(updatedAt),
      ),
    );
  }

  /// Records the delivery of an undelivered reminder.
  ///
  /// The conditional write makes delivery exactly-once: a second call for the
  /// same reminder affects no rows and returns 0, even when callers race.
  Future<int> markDelivered(String id, {required DateTime deliveredAt}) {
    return (update(
      reminders,
    )..where((t) => t.id.equals(id) & t.deliveredAt.isNull())).write(
      RemindersCompanion(
        deliveredAt: Value(deliveredAt),
        updatedAt: Value(deliveredAt),
      ),
    );
  }

  /// Marks an active reminder deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteReminder(String id, {required DateTime deletedAt}) {
    return (update(
      reminders,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      RemindersCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteReminder(String id) => (delete(
    reminders,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();

  /// Erases the soft-deleted reminders of one event or to-do for good.
  Future<int> permanentlyDeleteRemindersOf({String? eventId, String? todoId}) {
    assert((eventId == null) != (todoId == null));
    return (delete(reminders)..where(
          (t) =>
              t.deletedAt.isNotNull() &
              (eventId != null
                  ? t.eventId.equals(eventId)
                  : t.todoId.equals(todoId!)),
        ))
        .go();
  }

  /// Clears the soft-delete marker. Returns 0 when the reminder is missing or
  /// already active.
  Future<int> restoreReminder(String id, {required DateTime updatedAt}) {
    return (update(
      reminders,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      RemindersCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(updatedAt),
      ),
    );
  }
}
