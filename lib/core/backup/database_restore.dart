import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../ai/agent/agent_status.dart';
import '../database/app_database.dart';
import '../database/database_backup_service.dart';
import '../database/repositories/settings_repository.dart';
import '../trash/trash_service.dart';
import 'backup_library.dart';

/// Why a backup could not be prepared for a restore.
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

/// How a restore ended at the last start.
class RestoreResult {
  const RestoreResult({required this.succeeded, this.safetyBackupAt});

  final bool succeeded;

  /// The time of the backup made from the data that was replaced.
  final DateTime? safetyBackupAt;
}

/// Restores a backup in two halves, as `docs/architecture/RESTORE_DESIGN.md`
/// describes.
///
/// [prepare] works on a copy while the app runs. [applyPending] swaps the
/// files at the next start, before anything opens the database.
class DatabaseRestore {
  const DatabaseRestore({required this._support});

  /// The folder that holds the database, the backups and the pending restore.
  final Future<Directory> Function() _support;

  /// Checks and upgrades a copy of [backup], then makes the restore pending.
  ///
  /// Throws [RestoreException]; nothing is pending then.
  Future<void> prepare(BackupFile backup) async {
    final support = (await _support()).path;
    final source = backup.file.path;
    final problem = await Isolate.run(() => _prepare(support, source));
    if (problem != null) throw RestoreException(problem);
  }

  /// Drops a pending restore. The current data stays.
  Future<void> cancel() async {
    await _RestoreFiles((await _support()).path).ready.deleteIfExists();
  }

  /// The outcome of the restore at the last start, until [clearResult].
  Future<RestoreResult?> readResult() async {
    final file = _RestoreFiles((await _support()).path).result;
    if (!await file.exists()) return null;
    try {
      final values = json.decode(await file.readAsString()) as Map;
      final safety = values['safety_backup'] as String?;
      return RestoreResult(
        succeeded: values['succeeded'] as bool,
        safetyBackupAt: safety == null ? null : BackupLibrary.timeOf(safety),
      );
    } catch (error) {
      debugPrint('Restore result unreadable: $error');
      await file.deleteIfExists();
      return null;
    }
  }

  Future<void> clearResult() async {
    await _RestoreFiles((await _support()).path).result.deleteIfExists();
  }

  /// Applies a pending restore. Call it before the database is opened.
  ///
  /// Never throws: when the restore cannot be applied, the current data stays
  /// and [readResult] says so.
  static Future<void> applyPending(Directory support) async {
    try {
      final files = _RestoreFiles(support.path);
      if (!await files.folder.exists()) return;
      final path = support.path;
      // Checking and copying a large database would freeze the first frame.
      await Isolate.run(() => applyRestore(path));
    } catch (error, stackTrace) {
      debugPrint('Restore could not be applied: $error\n$stackTrace');
    }
  }
}

/// The files of a restore, all on the same volume as the database so that a
/// rename is one step.
class _RestoreFiles {
  _RestoreFiles(this.support);

  final String support;

  File get database => File(p.join(support, AppDatabase.fileName));
  Directory get backups => Directory(p.join(support, BackupLibrary.folderName));
  Directory get folder => Directory(p.join(support, 'restore'));

  /// A copy that is still being checked.
  File get candidate => File(p.join(folder.path, 'candidate.sqlite'));

  /// Its presence makes the restore pending.
  File get ready => File(p.join(folder.path, 'ready.sqlite'));

  /// Names the safety backup, so an interrupted start does not make a second.
  File get safety => File(p.join(folder.path, 'safety'));
  File get result => File(p.join(folder.path, 'result.json'));
}

extension on File {
  Future<void> deleteIfExists() async {
    if (await exists()) await delete();
  }

  /// SQLite's own files beside this database.
  Iterable<File> get sidecars =>
      ['-wal', '-shm', '-journal'].map((suffix) => File('$path$suffix'));

  Future<void> deleteWithSidecars() async {
    for (final file in [this, ...sidecars]) {
      await file.deleteIfExists();
    }
  }

  /// Writes the file through to the disk, so a rename cannot get ahead of it.
  Future<void> flushToDisk() async {
    final handle = await open(mode: FileMode.append);
    try {
      await handle.flush();
    } finally {
      await handle.close();
    }
  }
}

const _service = DatabaseBackupService();

/// Returns what went wrong, or null when the restore is pending.
Future<RestoreProblem?> _prepare(String support, String source) async {
  final files = _RestoreFiles(support);
  final candidate = files.candidate;
  try {
    await files.folder.create(recursive: true);
    await files.ready.deleteIfExists();
    await candidate.deleteWithSidecars();
    if (!await File(source).exists()) return RestoreProblem.unusable;
    await File(source).copy(candidate.path);
    await _service.verifyBackup(candidate);
    if (_schemaProblem(candidate) case final problem?) {
      await candidate.deleteWithSidecars();
      return problem;
    }
    await _upgrade(candidate);
    await _service.verifyBackup(candidate);
    await candidate.flushToDisk();
    await candidate.rename(files.ready.path);
    return null;
  } catch (error, stackTrace) {
    debugPrint('Restore could not be prepared: $error\n$stackTrace');
    try {
      await candidate.deleteWithSidecars();
    } on FileSystemException {
      // The next start deletes it.
    }
    return error is DatabaseBackupException
        ? RestoreProblem.unusable
        : RestoreProblem.failed;
  }
}

RestoreProblem? _schemaProblem(File candidate) {
  final handle = sqlite3.open(candidate.path, mode: OpenMode.readOnly);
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
    return version < 1 || own.first['found'] != 3
        ? RestoreProblem.unusable
        : null;
  } finally {
    handle.close();
  }
}

/// Brings the copy to the current schema and makes its settings safe.
Future<void> _upgrade(File candidate) async {
  final database = AppDatabase(NativeDatabase(candidate));
  try {
    final settings = SettingsRepository(database.settingsDao);
    // Otherwise the next start could erase items the user wants back.
    await settings.setString(
      TrashService.retentionStartKey,
      DateTime.now().toUtc().toIso8601String(),
    );
    // A restore must not bring back a permission that was turned off since.
    await settings.remove(PermissionPromptMode.settingKey);
    await settings.remove(TaskPermissionMode.settingKey);
    // Keeps the whole database in one file.
    await database.customStatement('PRAGMA journal_mode = DELETE');
  } finally {
    await database.close();
  }
}

/// The steps of applying a restore, for tests that stop after each one.
@visibleForTesting
enum RestoreStep { safetyBackup, logSettled, logDeleted, replaced, reported }

/// Applies the pending restore in [support], if there is one.
///
/// Every step can be cut off by a crash. Until [RestoreStep.replaced] the
/// current data is complete and the next start begins again.
@visibleForTesting
Future<void> applyRestore(
  String support, {
  void Function(RestoreStep step)? onStep,
}) async {
  final files = _RestoreFiles(support);
  await files.candidate.deleteWithSidecars();
  if (!await files.ready.exists()) {
    // The last start stopped between replacing the data and reporting it.
    if (await files.safety.exists()) await _report(files, succeeded: true);
    return;
  }

  try {
    await _service.verifyBackup(files.ready);
    if (await files.database.exists()) {
      await _makeSafetyBackup(files);
      onStep?.call(RestoreStep.safetyBackup);
      _settleLog(files.database);
      onStep?.call(RestoreStep.logSettled);
      for (final sidecar in files.database.sidecars) {
        await sidecar.deleteIfExists();
      }
      onStep?.call(RestoreStep.logDeleted);
    }
    await files.ready.rename(files.database.path);
  } catch (error, stackTrace) {
    debugPrint('Restore dropped: $error\n$stackTrace');
    // In this order, because a safety note without a pending restore means
    // that the data was replaced.
    await files.safety.deleteIfExists();
    await files.ready.deleteIfExists();
    await _report(files, succeeded: false);
    return;
  }
  onStep?.call(RestoreStep.replaced);
  await _report(files, succeeded: true);
  onStep?.call(RestoreStep.reported);
}

/// Backs up the current data, unless this restore already did.
Future<void> _makeSafetyBackup(_RestoreFiles files) async {
  if (await files.safety.exists()) {
    final name = await files.safety.readAsString();
    if (BackupLibrary.timeOf(name) != null &&
        await File(p.join(files.backups.path, name)).exists()) {
      return;
    }
  }
  final name = BackupLibrary.nameFor(DateTime.now().toUtc());
  final handle = sqlite3.open(files.database.path);
  try {
    await _service.createBackupOf(
      handle,
      File(p.join(files.backups.path, name)),
    );
  } finally {
    handle.close();
  }
  await files.safety.writeAsString(name, flush: true);
}

/// Moves everything in the write-ahead log into [database].
///
/// Throws when anything could still be only in the log, because the log is
/// deleted next.
void _settleLog(File database) {
  final handle = sqlite3.open(database.path);
  try {
    handle.execute('PRAGMA busy_timeout = 5000');
    final row = handle.select('PRAGMA wal_checkpoint(TRUNCATE)').first;
    if (row['busy'] != 0) throw StateError('The database is in use');
  } finally {
    handle.close();
  }
  final log = File('${database.path}-wal');
  if (log.existsSync() && log.lengthSync() > 0) {
    throw StateError('The write-ahead log is not empty');
  }
}

Future<void> _report(_RestoreFiles files, {required bool succeeded}) async {
  final safety = await files.safety.exists()
      ? await files.safety.readAsString()
      : null;
  await files.result.writeAsString(
    json.encode({'succeeded': succeeded, 'safety_backup': safety}),
    flush: true,
  );
  await files.safety.deleteIfExists();
}
