import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/backup_library.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../export/widgets/export_card.dart';
import '../../trash/pages/trash_page.dart';
import '../providers/backup_providers.dart';
import '../providers/restore_providers.dart';
import '../widgets/backup_tile.dart';
import '../widgets/cloud_backup_section.dart';
import 'restore_page.dart';

/// Lets the user back up everything the app stores, and manage the backups.
class YourDataPage extends ConsumerWidget {
  const YourDataPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backups = ref.watch(backupListProvider);
    final action = ref.watch(backupControllerProvider);
    final controller = ref.read(backupControllerProvider.notifier);
    ref.listen(
      backupControllerProvider,
      (_, next) => _report(context, ref, next),
    );

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.yourDataTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.maxContentWidth),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.sm,
              AppSpacing.xl,
              AppSpacing.xxxl,
            ),
            children: [
              _CreateBackupCard(
                isCreating: action is BackupCreating,
                onCreate: action.isBusy ? null : controller.create,
                isAdding: action is BackupAdding,
                onAdd: action.isBusy ? null : controller.addFromFile,
              ),
              const SizedBox(height: AppSpacing.md),
              const ExportCard(),
              const SizedBox(height: AppSpacing.md),
              const _TrashCard(),
              const SizedBox(height: AppSpacing.xxl),
              const SectionHeader(title: 'Backups'),
              backups.when(
                skipLoadingOnRefresh: true,
                skipLoadingOnReload: true,
                loading: () => const AppSkeleton(
                  label: 'Loading backups',
                  child: SkeletonTile(leading: true),
                ),
                error: (_, _) => EmptyState(
                  icon: Symbols.error_rounded,
                  title: 'Backups are unavailable',
                  message:
                      'Something went wrong while looking for your backups. '
                      'Nothing was changed.',
                  action: TextButton(
                    onPressed: () => ref.invalidate(backupListProvider),
                    child: const Text('Try again'),
                  ),
                ),
                data: (items) => items.isEmpty
                    ? const EmptyState(
                        icon: Symbols.inventory_2_rounded,
                        title: 'No backups yet',
                        message:
                            'Backups you create or add from a file appear '
                            'here, newest first.',
                      )
                    : Column(
                        children: [
                          for (final backup in items)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: BackupTile(
                                key: ValueKey(backup.name),
                                backup: backup,
                                isBusy: switch (action) {
                                  BackupDeleting(backup: final active) ||
                                  BackupCopying(
                                    backup: final active,
                                  ) => active.name == backup.name,
                                  _ => false,
                                },
                                onRestore: action.isBusy
                                    ? null
                                    : () => _openRestore(context, ref, backup),
                                onSaveCopy: action.isBusy
                                    ? null
                                    : () => controller.saveCopy(backup),
                                onDelete: action.isBusy
                                    ? null
                                    : () => _confirmDelete(
                                        context,
                                        controller,
                                        backup,
                                      ),
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: AppSpacing.xxl),
              const CloudBackupSection(),
            ],
          ),
        ),
      ),
    );
  }

  void _openRestore(BuildContext context, WidgetRef ref, BackupFile backup) {
    _showRestore(
      Navigator.of(context),
      ref.read(restoreControllerProvider.notifier),
      backup,
    );
  }

  void _showRestore(
    NavigatorState navigator,
    RestoreController controller,
    BackupFile backup,
  ) {
    controller.reset();
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => RestorePage(backup: backup)),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    BackupController controller,
    BackupFile backup,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this backup?'),
        content: Text(
          'The backup from ${backupTimeLabel(context, backup)} will be deleted '
          'for good. The data in the app stays as it is.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('backup-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete backup'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await controller.delete(backup);
  }

  void _report(BuildContext context, WidgetRef ref, BackupActionState state) {
    final message = switch (state) {
      BackupCreated() => 'Backup created',
      BackupAdded(:final added) =>
        added.wasHere
            ? 'This backup is already in the app'
            : 'Backup from ${backupTimeLabel(context, added.backup)} added',
      BackupDeleted() => 'Backup deleted',
      BackupFailed(failure: BackupFailure.create) =>
        'The backup could not be created. Your data was not changed.',
      BackupFailed(failure: BackupFailure.add) =>
        'The file could not be added. Check that there is free space, then try '
            'again. Your data was not changed.',
      BackupFailed(failure: BackupFailure.addUnusable) =>
        'This file is damaged or not a LatentSpace backup. Your data was not '
            'changed.',
      BackupFailed(failure: BackupFailure.addNewerVersion) =>
        'A newer version of LatentSpace made this backup. Update the app '
            'first. Your data was not changed.',
      BackupCopied() => 'Copy saved',
      BackupFailed(failure: BackupFailure.copy) =>
        'The copy could not be saved. The backup is still here.',
      BackupFailed(failure: BackupFailure.delete) =>
        'The backup could not be deleted. It is still here.',
      _ => null,
    };
    if (message == null) return;
    // Read now, because the message can outlive this page.
    final navigator = Navigator.of(context);
    final restore = ref.read(restoreControllerProvider.notifier);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: state is BackupAdded
              ? SnackBarAction(
                  label: 'Restore',
                  onPressed: () =>
                      _showRestore(navigator, restore, state.added.backup),
                )
              : null,
        ),
      );
  }
}

class _TrashCard extends StatelessWidget {
  const _TrashCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      key: const ValueKey('open-trash'),
      tone: AppSurfaceTone.plain,
      border: true,
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const TrashPage())),
      child: Row(
        children: [
          const AppIconBadge(icon: Symbols.delete_rounded),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.trashTitle, style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Restore what you deleted in the last 30 days',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Symbols.chevron_right_rounded,
            size: AppSizes.iconMd,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _CreateBackupCard extends StatelessWidget {
  const _CreateBackupCard({
    required this.isCreating,
    required this.onCreate,
    required this.isAdding,
    required this.onAdd,
  });

  final bool isCreating;
  final VoidCallback? onCreate;
  final bool isAdding;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Keep a copy', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'A backup holds your notes, plans, finances, memories and chats '
            'as they are now. Backups stay inside the app, so uninstalling '
            'LatentSpace removes them too. Save a copy to keep one elsewhere, '
            'and add it here again when you need it.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.icon(
                key: const ValueKey('backup-create'),
                onPressed: onCreate,
                icon: isCreating
                    ? const _ButtonProgress()
                    : const Icon(Symbols.add_rounded, size: AppSizes.iconMd),
                label: Text(isCreating ? 'Creating backup…' : 'Create backup'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('backup-add-file'),
                onPressed: onAdd,
                icon: isAdding
                    ? const _ButtonProgress()
                    : const Icon(
                        Symbols.upload_file_rounded,
                        size: AppSizes.iconMd,
                      ),
                label: Text(
                  isAdding ? 'Adding backup…' : 'Add a backup from a file',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ButtonProgress extends StatelessWidget {
  const _ButtonProgress();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: AppSizes.iconSm,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
