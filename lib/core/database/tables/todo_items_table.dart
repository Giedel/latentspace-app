import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'todo_lists_table.dart';

/// A to-do item.
///
/// Every timestamp is stored as UTC epoch milliseconds (`INTEGER`); converting
/// to a local time zone belongs to the UI or scheduling service. Items are
/// soft-deleted, so `deleted_at IS NULL` means the item is active, and
/// `completed_at IS NOT NULL` means it is done.
@DataClassName('TodoItem')
class TodoItems extends Table {
  TextColumn get id => text()();

  TextColumn get title => text().withLength(min: 1, max: 200)();

  TextColumn get details => text().nullable()();

  /// Optional due instant, stored as UTC epoch milliseconds.
  IntColumn get dueAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  /// Completion instant, stored as UTC epoch milliseconds. Null means the
  /// item is still open.
  IntColumn get completedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  /// Optional list. An erased list leaves its items without one.
  TextColumn get listId => text().nullable().references(
    TodoLists,
    #id,
    onDelete: KeyAction.setNull,
  )();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
