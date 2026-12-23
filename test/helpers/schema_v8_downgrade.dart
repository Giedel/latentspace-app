import 'package:latentspace/core/database/app_database.dart';

/// Removes the schema v8 additions so a test can replay the v7 → v8 upgrade.
///
/// The caller owns `PRAGMA foreign_keys` and `PRAGMA user_version`. Dropping
/// the finance tables also drops their indexes and seeded categories.
Future<void> downgradeSchemaV8(AppDatabase database) async {
  await database.customStatement('DROP TABLE IF EXISTS finance_budgets');
  await database.customStatement('DROP TABLE IF EXISTS finance_transactions');
  await database.customStatement('DROP TABLE IF EXISTS finance_categories');
}
