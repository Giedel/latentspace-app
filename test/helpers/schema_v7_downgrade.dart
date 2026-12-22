import 'package:latentspace/core/database/app_database.dart';

/// Removes the schema v7 additions so a test can replay the v6 → v7 upgrade.
///
/// The caller owns `PRAGMA foreign_keys` and `PRAGMA user_version`.
Future<void> downgradeSchemaV7(AppDatabase database) async {
  await database.customStatement('DROP TABLE IF EXISTS reminders');
  await database.customStatement('DROP TABLE IF EXISTS todo_items');
  await database.customStatement('DROP TABLE IF EXISTS schedule_events');
}
