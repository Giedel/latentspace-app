import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';

/// A scheduled event or appointment.
///
/// Every timestamp is stored as UTC epoch milliseconds (`INTEGER`); converting
/// to a local time zone belongs to the UI or scheduling service. Events are
/// soft-deleted, so `deleted_at IS NULL` means the event is active.
///
/// Recurrence is stored as an opaque iCalendar rule string (for example
/// `FREQ=WEEKLY;BYDAY=MO`). Expanding a rule into occurrences belongs to the
/// scheduling service.
@DataClassName('ScheduleEvent')
class ScheduleEvents extends Table {
  TextColumn get id => text()();

  TextColumn get title => text().withLength(min: 1, max: 200)();

  TextColumn get description => text().nullable()();

  TextColumn get location => text().nullable()();

  /// Event start instant, stored as UTC epoch milliseconds.
  IntColumn get startAt => integer().map(const UtcEpochMillisConverter())();

  /// Event end instant, stored as UTC epoch milliseconds.
  IntColumn get endAt => integer()
      .map(const UtcEpochMillisConverter())
      .check(const CustomExpression<bool>('end_at >= start_at'))();

  /// Optional iCalendar recurrence rule, for example `FREQ=WEEKLY;BYDAY=MO`.
  TextColumn get recurrenceRule => text().nullable()();

  /// Whether the event covers whole days instead of a period of time.
  ///
  /// Then [startAt] is UTC midnight of the first day and [endAt] is UTC
  /// midnight of the day after the last one. They stand for calendar dates, not
  /// instants, so the event stays on its days in every time zone.
  BoolColumn get allDay => boolean().withDefault(const Constant(false))();

  /// Name of the event's colour. Null means the default colour.
  TextColumn get color => text().nullable().check(
    const CustomExpression<bool>(
      "color IN ('lavender', 'teal', 'amber', 'rose', 'blue', 'slate')",
    ),
  )();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
