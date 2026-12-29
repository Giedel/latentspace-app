import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../database/app_database.dart';
import '../database/database_backup_service.dart';

/// Why a file cannot be used as a backup.
enum RestoreProblem {
  /// The file is missing, damaged, or not a LatentSpace database.
  unusable,

  /// A newer version of the app made it.
  newerVersion,

  /// Copying or upgrading it failed, for example because the disk is full.
  failed,
}

class RestoreException implements Exception {
  const RestoreException(this.problem);

  final RestoreProblem problem;

  @override
  String toString() => 'RestoreException(${problem.name})';
}

/// Returns why [file] cannot be restored, or null when it can.
///
/// Reads the whole file, so call it away from the UI isolate.
Future<RestoreProblem?> checkBackup(File file) async {
  try {
    await const DatabaseBackupService().verifyBackup(file);
  } on DatabaseBackupException {
    return RestoreProblem.unusable;
  }
  final handle = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    final version = handle.userVersion;
    if (version > AppDatabase.currentSchemaVersion) {
      return RestoreProblem.newerVersion;
    }
    // Drift would take version 0 for an empty file and create every table.
    final own = handle.select(
      "SELECT COUNT(*) AS found FROM sqlite_master WHERE type = 'table' "
      "AND name IN ('app_settings', 'agent_tasks', 'workspaces')",
    );
    if (version < 1 || own.first['found'] != 3) return RestoreProblem.unusable;
    return _hasForeignCode(handle) ? RestoreProblem.unusable : null;
  } finally {
    handle.close();
  }
}

/// Whether the file holds a trigger or view that the app did not create.
///
/// A trigger runs on later writes, so one from outside could turn a permission
/// back on after the restore turned it off.
bool _hasForeignCode(Database handle) {
  // SQLite leaves IF NOT EXISTS out of the text it stores.
  String normalize(String sql) => sql
      .replaceFirst('IF NOT EXISTS ', '')
      .trim()
      .split(RegExp(r'\s+'))
      .join(' ');
  final own = AppDatabase.triggers.map(normalize).toSet();
  return handle
      .select("SELECT sql FROM sqlite_master WHERE type IN ('trigger', 'view')")
      .any((row) => !own.contains(normalize(row['sql'] as String? ?? '')));
}

/// The time of the last change to the data in [file], or null when unknown.
///
/// It dates a backup whose file name no longer holds the time.
DateTime? lastChangeIn(File file) {
  final handle = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    final tables = handle.select(
      'SELECT m.name FROM sqlite_master AS m '
      'JOIN pragma_table_info(m.name) AS c '
      "WHERE m.type = 'table' AND c.name = 'updated_at'",
    );
    final now = DateTime.now().toUtc();
    DateTime? latest;
    for (final table in tables) {
      final name = (table['name'] as String).replaceAll('"', '""');
      final value = handle
          .select('SELECT MAX(updated_at) AS latest FROM "$name"')
          .first['latest'];
      if (value is! int || value <= 0) continue;
      // Older tables hold seconds and newer ones milliseconds.
      final millis = value < 100000000000 ? value * 1000 : value;
      if (millis > now.millisecondsSinceEpoch) continue;
      final time = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
      if (latest == null || time.isAfter(latest)) latest = time;
    }
    return latest;
  } finally {
    handle.close();
  }
}
