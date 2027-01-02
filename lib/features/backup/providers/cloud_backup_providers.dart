import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/backup/backup_check.dart';
import '../../../core/backup/backup_library.dart';
import '../../../core/backup/cloud_backup_gateway.dart';
import '../../../core/backup/google_drive_backup_gateway.dart';
import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';
import 'backup_providers.dart';

/// Injectable cloud backup gateway. Tests override this with a fake.
final cloudBackupGatewayProvider = Provider<CloudBackupGateway>(
  (ref) => GoogleDriveBackupGateway(),
);

/// Currently connected cloud account, or null when signed out.
final cloudAccountProvider = FutureProvider<CloudAccount?>(
  (ref) => ref.watch(cloudBackupGatewayProvider).currentAccount(),
);

/// Remote backups for the connected account, newest first.
final cloudBackupListProvider = FutureProvider<List<CloudBackupEntry>>((
  ref,
) async {
  final account = await ref.watch(cloudAccountProvider.future);
  if (account == null) return const [];
  return ref.watch(cloudBackupGatewayProvider).listBackups();
});

/// Current action or last outcome for cloud backup operations.
sealed class CloudBackupActionState {
  const CloudBackupActionState();

  bool get isBusy =>
      this is CloudSigningIn ||
      this is CloudSigningOut ||
      this is CloudUploading ||
      this is CloudDownloading ||
      this is CloudDeleting;
}

class CloudIdle extends CloudBackupActionState {
  const CloudIdle();
}

class CloudSigningIn extends CloudBackupActionState {
  const CloudSigningIn();
}

class CloudSignedIn extends CloudBackupActionState {
  const CloudSignedIn(this.account);

  final CloudAccount account;
}

class CloudSigningOut extends CloudBackupActionState {
  const CloudSigningOut();
}

class CloudSignedOut extends CloudBackupActionState {
  const CloudSignedOut();
}

class CloudUploading extends CloudBackupActionState {
  const CloudUploading();
}

class CloudUploaded extends CloudBackupActionState {
  const CloudUploaded(this.entry);

  final CloudBackupEntry entry;
}

class CloudDownloading extends CloudBackupActionState {
  const CloudDownloading(this.entry);

  final CloudBackupEntry entry;
}

class CloudDownloaded extends CloudBackupActionState {
  const CloudDownloaded(this.added);

  final AddedBackup added;
}

class CloudDeleting extends CloudBackupActionState {
  const CloudDeleting(this.entry);

  final CloudBackupEntry entry;
}

class CloudDeleted extends CloudBackupActionState {
  const CloudDeleted(this.entry);

  final CloudBackupEntry entry;
}

class CloudFailed extends CloudBackupActionState {
  const CloudFailed(this.message);

  final String message;
}

/// Manages optional Google Drive sign-in, snapshot upload, download, delete.
final cloudBackupControllerProvider =
    NotifierProvider<CloudBackupController, CloudBackupActionState>(
      CloudBackupController.new,
    );

class CloudBackupController extends Notifier<CloudBackupActionState> {
  @override
  CloudBackupActionState build() => const CloudIdle();

  Future<void> signIn() => _run(const CloudSigningIn(), () async {
    final account = await ref.read(cloudBackupGatewayProvider).signIn();
    if (account == null) return const CloudIdle();
    return CloudSignedIn(account);
  });

  Future<void> signOut() => _run(const CloudSigningOut(), () async {
    await ref.read(cloudBackupGatewayProvider).signOut();
    return const CloudSignedOut();
  });

  /// Creates a verified local snapshot and uploads it to Drive app data.
  Future<void> uploadNow() => _run(const CloudUploading(), () async {
    final library = ref.read(backupLibraryProvider);
    final backup = await library.create(ref.read(appDatabaseProvider));
    final entry = await ref
        .read(cloudBackupGatewayProvider)
        .uploadBackup(file: backup.file, fileName: backup.name);
    await ref
        .read(settingsRepositoryProvider)
        .setString(
          PreferenceKeys.lastCloudBackupAt,
          DateTime.now().toUtc().toIso8601String(),
        );
    ref.invalidate(backupListProvider);
    return CloudUploaded(entry);
  });

  /// Downloads [entry] into the local [BackupLibrary] for safe restore.
  Future<void> download(CloudBackupEntry entry) =>
      _run(CloudDownloading(entry), () async {
        final stream = await ref
            .read(cloudBackupGatewayProvider)
            .downloadBackup(entry);
        final added = await ref
            .read(backupLibraryProvider)
            .addFile(name: entry.name, content: stream);
        ref.invalidate(backupListProvider);
        return CloudDownloaded(added);
      });

  Future<void> delete(CloudBackupEntry entry) =>
      _run(CloudDeleting(entry), () async {
        await ref.read(cloudBackupGatewayProvider).deleteBackup(entry);
        return CloudDeleted(entry);
      });

  Future<void> _run(
    CloudBackupActionState busy,
    Future<CloudBackupActionState> Function() action,
  ) async {
    if (state.isBusy) return;
    state = busy;
    CloudBackupActionState result;
    try {
      result = await action();
    } on CloudBackupException catch (error) {
      result = error.code == CloudBackupErrorCode.cancelled
          ? const CloudIdle()
          : CloudFailed(error.message);
    } on RestoreException catch (error) {
      result = CloudFailed(switch (error.problem) {
        RestoreProblem.unusable =>
          'That Drive backup is damaged or not a LatentSpace backup.',
        RestoreProblem.newerVersion =>
          'A newer version of LatentSpace made that backup. Update the app '
              'first.',
        RestoreProblem.failed =>
          'Could not save the downloaded backup on this device.',
      });
    } catch (error, stackTrace) {
      debugPrint('Cloud backup action failed: $error\n$stackTrace');
      result = const CloudFailed(
        'Google Drive backup failed. Your local data was not changed.',
      );
    }
    if (!ref.mounted) return;
    ref.invalidate(cloudAccountProvider);
    ref.invalidate(cloudBackupListProvider);
    state = result;
  }
}
