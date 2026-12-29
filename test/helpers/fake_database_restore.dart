import 'dart:async';
import 'dart:io';

import 'package:latentspace/core/backup/backup_library.dart';
import 'package:latentspace/core/backup/backup_check.dart';
import 'package:latentspace/core/backup/database_restore.dart';

/// Records restores without touching files.
class FakeDatabaseRestore implements DatabaseRestore {
  final List<BackupFile> prepared = [];
  int cancelCalls = 0;
  int clearCalls = 0;

  /// Holds [prepare] back until completed.
  Completer<void>? gate;
  RestoreProblem? problem;
  bool cancelFails = false;
  RestoreResult? result;

  @override
  Future<void> prepare(BackupFile backup) async {
    prepared.add(backup);
    await gate?.future;
    if (problem case final problem?) throw RestoreException(problem);
  }

  @override
  Future<void> cancel() async {
    cancelCalls++;
    if (cancelFails) throw const FileSystemException('secret path');
  }

  @override
  Future<RestoreResult?> readResult() async => result;

  @override
  Future<void> clearResult() async {
    clearCalls++;
    result = null;
  }
}
