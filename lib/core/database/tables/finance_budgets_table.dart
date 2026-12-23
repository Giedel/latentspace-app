import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'finance_categories_table.dart';

/// A spending limit for one category.
///
/// A partial unique index (`category_id WHERE deleted_at IS NULL`) allows only
/// one active budget per category. Budgets are soft-deleted, so deleting a
/// budget frees the category for a new one. Money is stored as integers in
/// minor units plus an ISO 4217 currency code.
@DataClassName('FinanceBudget')
class FinanceBudgets extends Table {
  TextColumn get id => text()();

  TextColumn get categoryId => text().references(FinanceCategories, #id)();

  /// Amount in minor currency units.
  IntColumn get amountMinor => integer()();

  /// ISO 4217 currency code: exactly three uppercase letters.
  TextColumn get currency => text()
      .withLength(min: 3, max: 3)
      .check(const CustomExpression<bool>("currency GLOB '[A-Z][A-Z][A-Z]'"))();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
