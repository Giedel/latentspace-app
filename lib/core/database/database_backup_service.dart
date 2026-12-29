import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'app_database.dart';

/// Error categories reported by [DatabaseBackupService] without exposing raw
/// SQL or filesystem internals.
enum DatabaseBackupErrorCode {
  databaseStillOpen,
  backupNotFound,
  backupCorrupted,
  destinationExists,
  backupFailed,
  restoreFailed,
}

/// Typed, content-free error raised by [DatabaseBackupService].
class DatabaseBackupException implements Exception {
  const DatabaseBackupException(this.code, this.message);

  final DatabaseBackupErrorCode code;
  final String message;

  @override
  String toString() => 'DatabaseBackupException(${code.name}): $message';
}

/// Local SQLite backup, integrity verification, and safe restore service.
///
/// ## Required Caller Workflow for Restore
/// **Never restore over an open database.** Before calling [restoreBackup]:
/// 1. Close every open [AppDatabase] / SQLite connection pointing at
///    `targetFile` (and ensure no background task is writing to it).
/// 2. Call [restoreBackup] with `databaseClosed: true`.
/// 3. Reopen [AppDatabase] after [restoreBackup] succeeds (and run
///    `RecoveryService.recoverInterruptedTasks()` if needed).
class DatabaseBackupService {
  const DatabaseBackupService();

  /// Creates a consistent point-in-time backup of live [database] at
  /// [destination] using SQLite `VACUUM INTO`.
  ///
  /// Writes to a temporary file inside `destination.parent` first, verifies
  /// integrity, and then moves it into place.
  Future<void> createBackup(
    AppDatabase database,
    File destination, {
    bool overwrite = false,
  }) => _createBackup(
    database.customStatement,
    destination,
    overwrite: overwrite,
  );

  /// Like [createBackup], for a database the app has not opened.
  Future<void> createBackupOf(Database handle, File destination) =>
      _createBackup((sql) async => handle.execute(sql), destination);

  Future<void> _createBackup(
    Future<void> Function(String sql) execute,
    File destination, {
    bool overwrite = false,
  }) async {
    final parent = destination.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    if (!overwrite && await destination.exists()) {
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.destinationExists,
        'Backup destination already exists.',
      );
    }

    final staged = File(
      p.join(
        parent.path,
        '.${p.basename(destination.path)}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      final escaped = staged.path.replaceAll("'", "''");
      await execute("VACUUM INTO '$escaped'");
      await verifyBackup(staged);
      await staged.rename(destination.path);
    } on DatabaseBackupException {
      await _deleteIfExists(staged);
      rethrow;
    } catch (_) {
      await _deleteIfExists(staged);
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.backupFailed,
        'Could not create database backup.',
      );
    }
  }

  /// Opens [backupFile] read-only and verifies `PRAGMA integrity_check == ok`.
  Future<void> verifyBackup(File backupFile) async {
    if (!await backupFile.exists()) {
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.backupNotFound,
        'Backup file does not exist.',
      );
    }
    final length = await backupFile.length();
    if (length == 0) {
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.backupCorrupted,
        'Backup file is empty.',
      );
    }

    Database? handle;
    try {
      handle = sqlite3.open(backupFile.path, mode: OpenMode.readOnly);
      final rows = handle.select('PRAGMA integrity_check');
      if (rows.isEmpty || rows.first.values.first != 'ok') {
        throw const DatabaseBackupException(
          DatabaseBackupErrorCode.backupCorrupted,
          'Backup file failed integrity verification.',
        );
      }
    } on DatabaseBackupException {
      rethrow;
    } catch (_) {
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.backupCorrupted,
        'Backup file could not be read as a valid database.',
      );
    } finally {
      handle?.close();
    }
  }

  /// Safely restores [backupFile] over [targetFile].
  ///
  /// The caller **must** close all open Drift/SQLite connections to
  /// [targetFile] first and pass `databaseClosed: true`. Any existing `-wal`
  /// and `-shm` sidecar files are backed up and removed only after the staged
  /// restore succeeds; on any failure, the original database and sidecars are
  /// preserved.
  Future<void> restoreBackup({
    required File backupFile,
    required File targetFile,
    required bool databaseClosed,
  }) async {
    if (!databaseClosed) {
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.databaseStillOpen,
        'Close the database connection before restoring a backup.',
      );
    }

    await verifyBackup(backupFile);

    final parent = targetFile.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final staged = File(
      p.join(parent.path, '.${p.basename(targetFile.path)}.$stamp.restore'),
    );
    final originalBackup = File(
      p.join(parent.path, '.${p.basename(targetFile.path)}.$stamp.orig'),
    );
    final walFile = File('${targetFile.path}-wal');
    final shmFile = File('${targetFile.path}-shm');
    final walBackup = File('${originalBackup.path}-wal');
    final shmBackup = File('${originalBackup.path}-shm');

    var movedOriginal = false;
    var movedWal = false;
    var movedShm = false;

    try {
      await backupFile.copy(staged.path);
      await verifyBackup(staged);

      if (await targetFile.exists()) {
        await targetFile.rename(originalBackup.path);
        movedOriginal = true;
      }
      if (await walFile.exists()) {
        await walFile.rename(walBackup.path);
        movedWal = true;
      }
      if (await shmFile.exists()) {
        await shmFile.rename(shmBackup.path);
        movedShm = true;
      }

      await staged.rename(targetFile.path);

      await _deleteIfExists(originalBackup);
      await _deleteIfExists(walBackup);
      await _deleteIfExists(shmBackup);
    } on DatabaseBackupException {
      await _rollbackRestore(
        targetFile: targetFile,
        originalBackup: originalBackup,
        walFile: walFile,
        walBackup: walBackup,
        shmFile: shmFile,
        shmBackup: shmBackup,
        staged: staged,
        movedOriginal: movedOriginal,
        movedWal: movedWal,
        movedShm: movedShm,
      );
      rethrow;
    } catch (_) {
      await _rollbackRestore(
        targetFile: targetFile,
        originalBackup: originalBackup,
        walFile: walFile,
        walBackup: walBackup,
        shmFile: shmFile,
        shmBackup: shmBackup,
        staged: staged,
        movedOriginal: movedOriginal,
        movedWal: movedWal,
        movedShm: movedShm,
      );
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.restoreFailed,
        'Could not restore database backup; original database preserved.',
      );
    }
  }

  Future<void> _rollbackRestore({
    required File targetFile,
    required File originalBackup,
    required File walFile,
    required File walBackup,
    required File shmFile,
    required File shmBackup,
    required File staged,
    required bool movedOriginal,
    required bool movedWal,
    required bool movedShm,
  }) async {
    await _deleteIfExists(staged);
    if (movedOriginal && await originalBackup.exists()) {
      await _deleteIfExists(targetFile);
      await originalBackup.rename(targetFile.path);
    }
    if (movedWal && await walBackup.exists()) {
      await _deleteIfExists(walFile);
      await walBackup.rename(walFile.path);
    }
    if (movedShm && await shmBackup.exists()) {
      await _deleteIfExists(shmFile);
      await shmBackup.rename(shmFile.path);
    }
  }

  Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }
}
