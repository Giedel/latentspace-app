import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../database/database_backup_service.dart';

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
