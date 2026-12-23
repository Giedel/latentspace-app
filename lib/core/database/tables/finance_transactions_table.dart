import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';
import 'finance_categories_table.dart';

/// A single income or expense record.
///
/// Money is stored as integers, never doubles: [amountMinor] holds the amount
/// in minor units (for example cents) and [currency] holds the ISO 4217 code.
/// Transactions are soft-deleted, so `deleted_at IS NULL` means the row is
/// active. Budget math and validation beyond the table constraints belong to
/// the Finance domain service.
@DataClassName('FinanceTransaction')
class FinanceTransactions extends Table {
  TextColumn get id => text()();

  TextColumn get kind => text().check(
    const CustomExpression<bool>("kind IN ('expense', 'income')"),
  )();

  /// Amount in minor currency units. Always positive; [kind] carries the sign
  /// meaning.
  IntColumn get amountMinor =>
      integer().check(const CustomExpression<bool>('amount_minor > 0'))();

  /// ISO 4217 currency code: exactly three uppercase letters.
  TextColumn get currency => text()
      .withLength(min: 3, max: 3)
      .check(const CustomExpression<bool>("currency GLOB '[A-Z][A-Z][A-Z]'"))();

  /// Optional category. A removed category leaves the transaction intact.
  TextColumn get categoryId => text().nullable().references(
    FinanceCategories,
    #id,
    onDelete: KeyAction.setNull,
  )();

  TextColumn get note => text().withDefault(const Constant(''))();

  /// Calendar date of the transaction, stored as UTC midnight of that date
  /// (date-only semantic, not an instant). Range queries treat it as a
  /// half-open instant range.
  IntColumn get occurredAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
