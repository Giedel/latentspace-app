import 'dart:async';
import 'dart:io';

import 'package:latentspace/core/backup/backup_library.dart';
import 'package:latentspace/core/database/app_database.dart';

/// In-memory [BackupLibrary] whose actions can be delayed or made to fail.
class FakeBackupLibrary implements BackupLibrary {
  final List<BackupFile> backups = [];

  /// Thrown by [create] and [delete] while set.
  Object? error;

  /// Thrown by [list] while set.
  Object? listError;

  /// Holds [create] and [delete] back until completed.
  Completer<void>? gate;

  int createCalls = 0;

  /// The names given to [addFile].
  final List<String> addedNames = [];

  /// Whether [addFile] finds the file already here.
  bool hasFile = false;

  BackupFile add(DateTime createdAt, {int sizeInBytes = 2048}) {
    final backup = BackupFile(
      file: File('/backups/${createdAt.millisecondsSinceEpoch}.sqlite'),
      createdAt: createdAt,
      sizeInBytes: sizeInBytes,
    );
    backups.insert(0, backup);
    return backup;
  }

  Future<void> _wait() async {
    await gate?.future;
    if (error case final error?) throw error;
  }

  @override
  Future<BackupFile> create(AppDatabase database) async {
    createCalls++;
    await _wait();
    return add(DateTime.utc(2026, 12, 29, 6, 30, createCalls));
  }

  @override
  Future<AddedBackup> addFile({
    required String name,
    required Stream<List<int>> content,
  }) async {
    addedNames.add(name);
    await _wait();
    return AddedBackup(
      hasFile ? backups.first : add(DateTime.utc(2025, 3, 4, 12)),
      wasHere: hasFile,
    );
  }

  @override
  Future<List<BackupFile>> list() async {
    if (listError case final error?) throw error;
    return List.of(backups);
  }

  @override
  Future<void> delete(BackupFile backup) async {
    await _wait();
    backups.remove(backup);
  }

  @override
  Future<void> verify(BackupFile backup) async {}
}
