import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'schedule_events_table.dart';
import 'todo_items_table.dart';

/// A time-based reminder for an event, a to-do item, or a standalone topic.
///
/// Every timestamp is stored as UTC epoch milliseconds (`INTEGER`); converting
/// to a local time zone belongs to the UI or scheduling service.
///
/// [deliveredAt] is the delivery state: null means the reminder has not been
/// delivered yet. The DAO only sets it with a conditional update, so a
/// reminder can never be delivered twice even if two callers race.
@DataClassName('Reminder')
class Reminders extends Table {
  TextColumn get id => text()();

  /// Optional standalone title. A reminder can instead be titled by the event
  /// or to-do item it links to.
  TextColumn get title => text().nullable()();

  /// Trigger instant, stored as UTC epoch milliseconds.
  IntColumn get triggerAt => integer().map(const UtcEpochMillisConverter())();

  /// Optional link to the event this reminder belongs to.
  TextColumn get eventId => text().nullable().references(
    ScheduleEvents,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Optional link to the to-do item this reminder belongs to.
  TextColumn get todoId => text().nullable().references(
    TodoItems,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Delivery instant, stored as UTC epoch milliseconds. Null until delivered.
  IntColumn get deliveredAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
