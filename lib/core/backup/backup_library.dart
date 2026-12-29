import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../database/database_backup_service.dart';
import 'backup_check.dart';

/// One database backup stored in the app's private folder.
class BackupFile {
  const BackupFile({
    required this.file,
    required this.createdAt,
    required this.sizeInBytes,
  });

  final File file;
  final DateTime createdAt;
  final int sizeInBytes;

  /// File name, which also identifies the backup inside its library.
  String get name => p.basename(file.path);
}

/// A backup that came from outside the app.
class AddedBackup {
  const AddedBackup(this.backup, {required this.wasHere});

  final BackupFile backup;

  /// Whether the library already held the same file.
  final bool wasHere;
}

/// The app-private collection of database backups.
///
/// [DatabaseBackupService] creates and verifies each file; this class owns the
/// folder, the naming, and which files count as backups.
class BackupLibrary {
  BackupLibrary({
    required this._folder,
    this._service = const DatabaseBackupService(),
    this._now = DateTime.now,
  });

  /// The folder of backups, beside the database.
  static const folderName = 'backups';

  /// Names hold a UTC time, so they stay in order across time zones.
  static final RegExp _namePattern = RegExp(
    r'^latentspace-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})(\d{3})Z\.sqlite$',
  );

  final Future<Directory> Function() _folder;
  final DatabaseBackupService _service;
  final DateTime Function() _now;

  /// Creates and verifies a backup of [database].
  ///
  /// Throws [DatabaseBackupException] when it cannot be created.
  Future<BackupFile> create(AppDatabase database) async {
    final createdAt = _now().toUtc();
    final folder = await _folder();
    final file = File(p.join(folder.path, nameFor(createdAt)));
    try {
      await _service.createBackup(database, file);
      return BackupFile(
        file: file,
        createdAt: timeOf(p.basename(file.path))!,
        sizeInBytes: await file.length(),
      );
    } on FileSystemException {
      throw const DatabaseBackupException(
        DatabaseBackupErrorCode.backupFailed,
        'Could not create database backup.',
      );
    }
  }

  /// Adds the backup in [content], a file from outside the app called [name].
  ///
  /// Throws a [RestoreException] when it cannot be restored. Nothing is kept
  /// then.
  Future<AddedBackup> addFile({
    required String name,
    required Stream<List<int>> content,
  }) async {
    final folder = await _folder();
    await folder.create(recursive: true);
    // Not a backup name, so an unfinished copy is never listed. The next
    // import replaces what a crash leaves behind.
    final staged = File(p.join(folder.path, '.import.tmp'));
    try {
      await _writeDatabase(content, staged);
      final path = staged.path;
      final (problem, lastChange) = await Isolate.run(() async {
        final file = File(path);
        final problem = await checkBackup(file);
        return (problem, problem == null ? lastChangeIn(file) : null);
      });
      if (problem != null) throw RestoreException(problem);

      var createdAt = _timeWithin(name) ?? lastChange ?? _now().toUtc();
      var target = File(p.join(folder.path, nameFor(createdAt)));
      var wasHere = false;
      while (await target.exists()) {
        final other = target.path;
        wasHere = await Isolate.run(() => _haveSameBytes(path, other));
        if (wasHere) break;
        // Keeps both, for example when the one here is damaged.
        createdAt = createdAt.add(const Duration(milliseconds: 1));
        target = File(p.join(folder.path, nameFor(createdAt)));
      }
      if (!wasHere) await staged.rename(target.path);
      return AddedBackup(
        BackupFile(
          file: target,
          createdAt: timeOf(p.basename(target.path))!,
          sizeInBytes: await target.length(),
        ),
        wasHere: wasHere,
      );
    } finally {
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        final file = File('${staged.path}$suffix');
        if (await file.exists()) await file.delete();
      }
    }
  }

  /// Writes [content] to [target], and stops at once when it is not a database,
  /// so picking a large video does not fill the disk.
  static Future<void> _writeDatabase(
    Stream<List<int>> content,
    File target,
  ) async {
    const header = 'SQLite format 3\u0000';
    final output = await target.open(mode: FileMode.write);
    try {
      var checked = 0;
      await for (final chunk in content) {
        for (var i = 0; checked < header.length && i < chunk.length; i++) {
          if (chunk[i] != header.codeUnitAt(checked++)) {
            throw const RestoreException(RestoreProblem.unusable);
          }
        }
        await output.writeFrom(chunk);
      }
      await output.flush();
    } finally {
      await output.close();
    }
  }

  static bool _haveSameBytes(String first, String second) {
    final a = File(first).openSync();
    final b = File(second).openSync();
    try {
      if (a.lengthSync() != b.lengthSync()) return false;
      const size = 1 << 16;
      while (true) {
        final left = a.readSync(size);
        final right = b.readSync(size);
        if (!listEquals(left, right)) return false;
        if (left.isEmpty) return true;
      }
    } finally {
      a.closeSync();
      b.closeSync();
    }
  }

  /// Every backup, newest first. Files that are not backups are left out.
  Future<List<BackupFile>> list() async {
    final folder = await _folder();
    if (!await folder.exists()) return const [];
    final backups = <BackupFile>[];
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is! File) continue;
      final createdAt = timeOf(p.basename(entry.path));
      if (createdAt == null) continue;
      backups.add(
        BackupFile(
          file: entry,
          createdAt: createdAt,
          sizeInBytes: await entry.length(),
        ),
      );
    }
    backups.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return backups;
  }

  /// Checks that [backup] is still a readable, undamaged database.
  Future<void> verify(BackupFile backup) => _service.verifyBackup(backup.file);

  /// Deletes [backup]. One that is already gone counts as deleted.
  Future<void> delete(BackupFile backup) async {
    final folder = await _folder();
    if (timeOf(backup.name) == null ||
        !p.equals(backup.file.parent.path, folder.path)) {
      throw ArgumentError.value(backup.name, 'backup', 'Not in this library');
    }
    if (await backup.file.exists()) await backup.file.delete();
  }

  /// The file name of a backup made at [utc].
  static String nameFor(DateTime utc) {
    String pad(int value, [int width = 2]) => '$value'.padLeft(width, '0');
    return 'latentspace-${pad(utc.year, 4)}${pad(utc.month)}${pad(utc.day)}-'
        '${pad(utc.hour)}${pad(utc.minute)}${pad(utc.second)}'
        '${pad(utc.millisecond, 3)}Z.sqlite';
  }

  /// The time in a name that was changed around it, such as
  /// `latentspace-20261229-063005042Z (1).sqlite`.
  static DateTime? _timeWithin(String name) {
    final match = RegExp(r'latentspace-\d{8}-\d{9}Z').firstMatch(name);
    return match == null ? null : timeOf('${match.group(0)}.sqlite');
  }

  /// The UTC time in the backup name [name], or null for any other file.
  static DateTime? timeOf(String name) {
    final match = _namePattern.firstMatch(name);
    if (match == null) return null;
    int part(int index) => int.parse(match.group(index)!);
    final time = DateTime.utc(
      part(1),
      part(2),
      part(3),
      part(4),
      part(5),
      part(6),
      part(7),
    );
    // DateTime rolls 31 February over into March; such a name is not ours.
    return nameFor(time) == name ? time : null;
  }
}
