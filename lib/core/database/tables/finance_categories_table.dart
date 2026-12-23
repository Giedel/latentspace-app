import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';

/// A finance category such as Groceries or Salary.
///
/// [kind] is `expense` or `income` and is enforced by the table. Categories are
/// soft-deleted, so `deleted_at IS NULL` means the category is active. Name
/// uniqueness and merge policy belong to the Finance domain service, not this
/// table.
@DataClassName('FinanceCategory')
class FinanceCategories extends Table {
  TextColumn get id => text()();

  TextColumn get name => text().withLength(min: 1, max: 100)();

  TextColumn get kind => text().check(
    const CustomExpression<bool>("kind IN ('expense', 'income')"),
  )();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
