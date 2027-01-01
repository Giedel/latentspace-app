import 'package:latentspace/core/database/app_database.dart';

/// Removes the schema v11 additions. Run it before [schemaV10Removals].
const schemaV11Removals = ['ALTER TABLE agent_tasks DROP COLUMN goal_outcome'];

/// Removes the schema v10 additions. Run it before any older downgrade.
const schemaV10Removals = [
  'DROP INDEX IF EXISTS idx_todo_items_list_id',
  'ALTER TABLE todo_items DROP COLUMN list_id',
  'ALTER TABLE schedule_events DROP COLUMN all_day',
  'ALTER TABLE schedule_events DROP COLUMN color',
  'ALTER TABLE notes DROP COLUMN rich_content',
  'ALTER TABLE notes DROP COLUMN pinned_at',
  'DROP TABLE finance_goals',
  'DROP TABLE finance_bills',
  'DROP TABLE todo_lists',
];

/// Removes the additions since schema v9 so a test can replay the v9 → v10 upgrade.
///
/// The caller owns `PRAGMA foreign_keys` and `PRAGMA user_version`.
Future<void> downgradeSchemaV10(AppDatabase database) async {
  for (final statement in [...schemaV11Removals, ...schemaV10Removals]) {
    await database.customStatement(statement);
  }
}
