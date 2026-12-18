import 'package:latentspace/core/database/app_database.dart';

/// Removes the schema v6 additions so a test can replay the v5 → v6 upgrade.
///
/// The caller owns `PRAGMA foreign_keys` and `PRAGMA user_version`.
Future<void> downgradeSchemaV6(AppDatabase database) async {
  await database.customStatement(
    'DROP TRIGGER IF EXISTS trg_domain_action_journal_creation_order',
  );
  await database.customStatement(
    'DROP TABLE IF EXISTS domain_action_journal',
  );
  await database.customStatement(
    'DROP TABLE IF EXISTS reversal_failure_reports',
  );
  await database.customStatement(
    'ALTER TABLE agent_tasks DROP COLUMN user_message_id',
  );
  await database.customStatement(
    'ALTER TABLE agent_tasks DROP COLUMN assistant_message_id',
  );
  await database.customStatement(
    'ALTER TABLE file_snapshots DROP COLUMN action',
  );
  await database.customStatement(
    'ALTER TABLE file_snapshots DROP COLUMN prior_existed',
  );
  await database.customStatement(
    'ALTER TABLE file_snapshots DROP COLUMN expected_exists',
  );
  await database.customStatement(
    'ALTER TABLE file_snapshots DROP COLUMN expected_checksum',
  );
}
