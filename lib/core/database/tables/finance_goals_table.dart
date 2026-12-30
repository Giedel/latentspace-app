import 'package:drift/drift.dart';

import '../converters/utc_epoch_millis_converter.dart';

/// An amount the user is saving for.
///
/// [savedMinor] is what the user says is put aside. It is not a transaction, so
/// it never changes income or expenses. Goals are soft-deleted, so
/// `deleted_at IS NULL` means the goal is active.
@DataClassName('FinanceGoal')
class FinanceGoals extends Table {
  TextColumn get id => text()();

  TextColumn get name => text().withLength(min: 1, max: 100)();

  /// Target in minor currency units.
  IntColumn get targetMinor =>
      integer().check(const CustomExpression<bool>('target_minor > 0'))();

  /// Saved so far in minor currency units. It may pass the target.
  IntColumn get savedMinor => integer()
      .withDefault(const Constant(0))
      .check(const CustomExpression<bool>('saved_minor >= 0'))();

  /// ISO 4217 currency code: exactly three uppercase letters.
  TextColumn get currency => text()
      .withLength(min: 3, max: 3)
      .check(const CustomExpression<bool>("currency GLOB '[A-Z][A-Z][A-Z]'"))();

  /// Optional calendar date to reach the target, stored as UTC midnight.
  IntColumn get targetDate =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  IntColumn get createdAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get updatedAt => integer().map(const UtcEpochMillisConverter())();

  IntColumn get deletedAt =>
      integer().map(const UtcEpochMillisConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
