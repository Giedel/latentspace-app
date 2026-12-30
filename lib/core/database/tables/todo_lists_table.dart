import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';

/// A named list of to-dos, such as Work or Groceries.
///
/// Lists are soft-deleted, so `deleted_at IS NULL` means the list is active.
/// Name uniqueness belongs to the Scheduling domain service, not this table.
@DataClassName('TodoList')
class TodoLists extends Table {
  TextColumn get id => text()();

  TextColumn get name => text().withLength(min: 1, max: 100)();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
