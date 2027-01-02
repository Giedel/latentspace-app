import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/backup_library.dart';
import '../../../core/backup/cloud_backup_gateway.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../providers/cloud_backup_providers.dart';
import '../providers/restore_providers.dart';
import '../pages/restore_page.dart';

/// Optional Google Drive app-data backup section shown on Your Data.
class CloudBackupSection extends ConsumerWidget {
  const CloudBackupSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(cloudAccountProvider);
    final action = ref.watch(cloudBackupControllerProvider);
    final controller = ref.read(cloudBackupControllerProvider.notifier);

    ref.listen(
      cloudBackupControllerProvider,
      (_, next) => _report(context, ref, next),
    );

    return AppSurface(
      key: const ValueKey('cloud-backup-card'),
      tone: AppSurfaceTone.plain,
      border: true,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: account.when(
        loading: () => Text(
          'Checking Google Drive connection…',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        error: (_, _) => _SignedOutView(
          isSigningIn: action is CloudSigningIn,
          onSignIn: action.isBusy ? null : controller.signIn,
        ),
        data: (signedIn) => signedIn == null
            ? _SignedOutView(
                isSigningIn: action is CloudSigningIn,
                onSignIn: action.isBusy ? null : controller.signIn,
              )
            : _SignedInView(
                account: signedIn,
                action: action,
                onUpload: action.isBusy ? null : controller.uploadNow,
                onSignOut: action.isBusy ? null : controller.signOut,
                onDownload: (entry) => controller.download(entry),
                onDelete: (entry) => _confirmDelete(context, controller, entry),
              ),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    CloudBackupController controller,
    CloudBackupEntry entry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Drive backup?'),
        content: Text(
          '"${entry.name}" will be removed from Google Drive app data. '
          'Your local data stays as it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('cloud-backup-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await controller.delete(entry);
  }

  void _report(
    BuildContext context,
    WidgetRef ref,
    CloudBackupActionState state,
  ) {
    final message = switch (state) {
      CloudSignedIn(:final account) => 'Connected to ${account.email}',
      CloudSignedOut() => 'Disconnected from Google Drive',
      CloudUploaded() => 'Backup uploaded to Google Drive',
      CloudDownloaded(:final added) =>
        added.wasHere
            ? 'This Drive backup is already on your device'
            : 'Drive backup downloaded',
      CloudDeleted() => 'Drive backup deleted',
      CloudFailed(:final message) => message,
      _ => null,
    };
    if (message == null) return;
    final navigator = Navigator.of(context);
    final restore = ref.read(restoreControllerProvider.notifier);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: state is CloudDownloaded
              ? SnackBarAction(
                  label: 'Restore',
                  onPressed: () {
                    restore.reset();
                    navigator.push(
                      MaterialPageRoute<void>(
                        builder: (_) => RestorePage(backup: state.added.backup),
                      ),
                    );
                  },
                )
              : null,
        ),
      );
  }
}

class _SignedOutView extends StatelessWidget {
  const _SignedOutView({required this.isSigningIn, required this.onSignIn});

  final bool isSigningIn;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const AppIconBadge(icon: Symbols.cloud_sync_rounded),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text('Google Drive backup', style: theme.textTheme.titleMedium),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Optional. Store backup snapshots in your private Google Drive app '
          'data folder. LatentSpace has no server and cannot read your other '
          'Drive files.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton.icon(
          key: const ValueKey('cloud-backup-signin'),
          onPressed: onSignIn,
          icon: isSigningIn
              ? const _SmallSpinner()
              : const Icon(Symbols.login_rounded, size: AppSizes.iconMd),
          label: Text(isSigningIn ? 'Connecting…' : 'Connect Google Drive'),
        ),
      ],
    );
  }
}

class _SignedInView extends ConsumerWidget {
  const _SignedInView({
    required this.account,
    required this.action,
    required this.onUpload,
    required this.onSignOut,
    required this.onDownload,
    required this.onDelete,
  });

  final CloudAccount account;
  final CloudBackupActionState action;
  final VoidCallback? onUpload;
  final VoidCallback? onSignOut;
  final ValueChanged<CloudBackupEntry> onDownload;
  final ValueChanged<CloudBackupEntry> onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final remoteBackups = ref.watch(cloudBackupListProvider);
    final isUploading = action is CloudUploading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const AppIconBadge(icon: Symbols.cloud_done_rounded),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Google Drive backup', style: theme.textTheme.titleMedium),
                  Text(
                    account.email,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              key: const ValueKey('cloud-backup-signout'),
              onPressed: onSignOut,
              child: const Text('Sign out'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.icon(
          key: const ValueKey('cloud-backup-upload'),
          onPressed: onUpload,
          icon: isUploading
              ? const _SmallSpinner()
              : const Icon(Symbols.cloud_upload_rounded, size: AppSizes.iconMd),
          label: Text(isUploading ? 'Backing up…' : 'Back up to Drive'),
        ),
        const SizedBox(height: AppSpacing.md),
        remoteBackups.when(
          loading: () => const AppSkeleton(
            label: 'Loading Drive backups',
            child: SkeletonLines(count: 2),
          ),
          error: (_, _) => Row(
            children: [
              Expanded(
                child: Text(
                  'Could not load Drive backups.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => ref.invalidate(cloudBackupListProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
          data: (entries) {
            if (entries.isEmpty) {
              return Text(
                'No backups in Google Drive yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            }
            return Column(
              children: [
                for (final entry in entries)
                  _RemoteBackupRow(
                    key: ValueKey('cloud-entry-${entry.id}'),
                    entry: entry,
                    isBusy: switch (action) {
                      CloudDownloading(entry: final active) ||
                      CloudDeleting(entry: final active) => active.id == entry.id,
                      _ => false,
                    },
                    onDownload: action.isBusy ? null : () => onDownload(entry),
                    onDelete: action.isBusy ? null : () => onDelete(entry),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _RemoteBackupRow extends StatelessWidget {
  const _RemoteBackupRow({
    super.key,
    required this.entry,
    required this.isBusy,
    required this.onDownload,
    required this.onDelete,
  });

  final CloudBackupEntry entry;
  final bool isBusy;
  final VoidCallback? onDownload;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sizeKb = (entry.sizeInBytes / 1024).ceil();
    final created = entry.createdAt.toLocal();
    final date =
        '${created.year}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')} '
        '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  BackupLibrary.timeOf(entry.name) != null ? date : entry.name,
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  '$sizeKb KB',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (isBusy)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.sm),
              child: _SmallSpinner(),
            )
          else ...[
            IconButton(
              tooltip: 'Download for restore',
              icon: const Icon(Symbols.cloud_download_rounded),
              onPressed: onDownload,
            ),
            IconButton(
              tooltip: 'Delete Drive backup',
              icon: const Icon(Symbols.delete_outline_rounded),
              onPressed: onDelete,
            ),
          ],
        ],
      ),
    );
  }
}

class _SmallSpinner extends StatelessWidget {
  const _SmallSpinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: AppSizes.iconSm,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
