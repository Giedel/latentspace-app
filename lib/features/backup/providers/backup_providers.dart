import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/backup/backup_library.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/services/service_providers.dart';

/// The app-private folder of database backups.
final backupLibraryProvider = Provider<BackupLibrary>(
  (ref) => BackupLibrary(
    folder: () async {
      final support = await getApplicationSupportDirectory();
      return Directory(p.join(support.path, 'backups'));
    },
  ),
);

/// Every backup on this device, newest first.
final backupListProvider = FutureProvider<List<BackupFile>>(
  (ref) => ref.watch(backupLibraryProvider).list(),
);

/// What the backup controller is doing, or how its last action ended.
sealed class BackupActionState {
  const BackupActionState();

  bool get isBusy =>
      this is BackupCreating || this is BackupDeleting || this is BackupCopying;
}

class BackupIdle extends BackupActionState {
  const BackupIdle();
}

class BackupCreating extends BackupActionState {
  const BackupCreating();
}

class BackupDeleting extends BackupActionState {
  const BackupDeleting(this.backup);

  final BackupFile backup;
}

/// A copy is being saved outside the app.
class BackupCopying extends BackupActionState {
  const BackupCopying(this.backup);

  final BackupFile backup;
}

class BackupCopied extends BackupActionState {
  const BackupCopied();
}

class BackupCreated extends BackupActionState {
  const BackupCreated(this.backup);

  final BackupFile backup;
}

class BackupDeleted extends BackupActionState {
  const BackupDeleted(this.backup);

  final BackupFile backup;
}

enum BackupFailure { create, delete, copy }

class BackupFailed extends BackupActionState {
  const BackupFailed(this.failure);

  final BackupFailure failure;
}

/// Creates and deletes backups, one action at a time.
final backupControllerProvider =
    NotifierProvider<BackupController, BackupActionState>(BackupController.new);

class BackupController extends Notifier<BackupActionState> {
  @override
  BackupActionState build() => const BackupIdle();

  Future<void> create() => _run(
    const BackupCreating(),
    BackupFailure.create,
    (library) async =>
        BackupCreated(await library.create(ref.read(appDatabaseProvider))),
  );

  Future<void> delete(BackupFile backup) =>
      _run(BackupDeleting(backup), BackupFailure.delete, (library) async {
        await library.delete(backup);
        return BackupDeleted(backup);
      });

  /// Saves a copy of [backup] where the user chooses.
  Future<void> saveCopy(BackupFile backup) =>
      _run(BackupCopying(backup), BackupFailure.copy, (_) async {
        final saved = await ref
            .read(fileSaverProvider)
            .save(
              source: backup.file,
              fileName: backup.name,
              mimeType: 'application/vnd.sqlite3',
            );
        return saved ? const BackupCopied() : const BackupIdle();
      });

  /// Ignores a request that arrives while another action is running, so a
  /// double tap cannot create two backups.
  Future<void> _run(
    BackupActionState busy,
    BackupFailure failure,
    Future<BackupActionState> Function(BackupLibrary library) action,
  ) async {
    if (state.isBusy) return;
    state = busy;
    BackupActionState result;
    try {
      result = await action(ref.read(backupLibraryProvider));
    } catch (error, stackTrace) {
      debugPrint('Backup ${failure.name} failed: $error\n$stackTrace');
      result = BackupFailed(failure);
    }
    if (!ref.mounted) return;
    ref.invalidate(backupListProvider);
    state = result;
  }
}
