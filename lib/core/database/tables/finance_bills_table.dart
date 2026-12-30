import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'finance_categories_table.dart';

/// A payment that comes back, such as rent.
///
/// A bill is only a plan. Paying it adds a transaction and moves [nextDueOn].
/// Dates are calendar dates stored as UTC midnight. Bills are soft-deleted, so
/// `deleted_at IS NULL` means the bill is active.
@DataClassName('FinanceBill')
class FinanceBills extends Table {
  TextColumn get id => text()();

  TextColumn get name => text().withLength(min: 1, max: 100)();

  /// Amount in minor currency units.
  IntColumn get amountMinor =>
      integer().check(const CustomExpression<bool>('amount_minor > 0'))();

  /// ISO 4217 currency code: exactly three uppercase letters.
  TextColumn get currency => text()
      .withLength(min: 3, max: 3)
      .check(const CustomExpression<bool>("currency GLOB '[A-Z][A-Z][A-Z]'"))();

  /// Optional category. A removed category leaves the bill intact.
  TextColumn get categoryId => text().nullable().references(
    FinanceCategories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  TextColumn get frequency => text().check(
    const CustomExpression<bool>(
      "frequency IN ('weekly', 'monthly', 'yearly')",
    ),
  )();

  /// The date the pattern starts from. Later dates are counted from it, so a
  /// bill of the 31st returns to the 31st after a shorter month.
  IntColumn get firstDueOn => integer().map(const UtcEpochMillisConverter())();

  /// The next date that is not paid yet.
  IntColumn get nextDueOn => integer().map(const UtcEpochMillisConverter())();

  BoolColumn get showOnCalendar =>
      boolean().withDefault(const Constant(true))();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
