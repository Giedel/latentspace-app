import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/backup/backup_library.dart';
import '../../../core/backup/backup_check.dart';
import '../../../core/backup/database_restore.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';

final databaseRestoreProvider = Provider<DatabaseRestore>(
  (ref) => const DatabaseRestore(support: getApplicationSupportDirectory),
);

/// How the restore at the last start ended, or null when there was none.
final restoreResultProvider = FutureProvider<RestoreResult?>((ref) async {
  try {
    return await ref.watch(databaseRestoreProvider).readResult();
  } catch (error) {
    debugPrint('Restore result unavailable: $error');
    return null;
  }
});

/// Why a restore did not become pending.
enum RestoreFailure { assistantBusy, unusable, newerVersion, failed }

sealed class RestoreState {
  const RestoreState();

  /// Whether the user has to stay on the restore screen.
  bool get locksApp => this is RestorePreparing || this is RestoreReady;
}

class RestoreIdle extends RestoreState {
  const RestoreIdle();
}

class RestorePreparing extends RestoreState {
  const RestorePreparing();
}

/// The restore happens at the next start, unless it is cancelled.
class RestoreReady extends RestoreState {
  const RestoreReady({this.cancelFailed = false});

  final bool cancelFailed;
}

class RestoreCancelled extends RestoreState {
  const RestoreCancelled();
}

class RestoreFailed extends RestoreState {
  const RestoreFailed(this.failure);

  final RestoreFailure failure;
}

final restoreControllerProvider =
    NotifierProvider<RestoreController, RestoreState>(RestoreController.new);

/// Prepares or cancels one restore. The next start applies it.
class RestoreController extends Notifier<RestoreState> {
  @override
  RestoreState build() => const RestoreIdle();

  /// Forgets how an earlier attempt ended.
  void reset() {
    if (!state.locksApp) state = const RestoreIdle();
  }

  Future<void> prepare(BackupFile backup) async {
    if (state.locksApp) return;
    if (ref.read(chatControllerProvider).isBusy) {
      state = const RestoreFailed(RestoreFailure.assistantBusy);
      return;
    }
    state = const RestorePreparing();
    ref.read(assistantOverlayControllerProvider.notifier).close();
    RestoreState result;
    try {
      await ref.read(databaseRestoreProvider).prepare(backup);
      result = const RestoreReady();
    } on RestoreException catch (error) {
      result = RestoreFailed(switch (error.problem) {
        RestoreProblem.unusable => RestoreFailure.unusable,
        RestoreProblem.newerVersion => RestoreFailure.newerVersion,
        RestoreProblem.failed => RestoreFailure.failed,
      });
    } catch (error, stackTrace) {
      debugPrint('Restore failed: $error\n$stackTrace');
      result = const RestoreFailed(RestoreFailure.failed);
    }
    if (ref.mounted) state = result;
  }

  Future<void> cancel() async {
    if (state is! RestoreReady) return;
    RestoreState result;
    try {
      await ref.read(databaseRestoreProvider).cancel();
      result = const RestoreCancelled();
    } catch (error, stackTrace) {
      debugPrint('Restore not cancelled: $error\n$stackTrace');
      result = const RestoreReady(cancelFailed: true);
    }
    if (ref.mounted) state = result;
  }
}
