import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/backup_library.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';

/// Local date and time of [backup], in the user's clock format.
String backupTimeLabel(BuildContext context, BackupFile backup) =>
    backupTimeText(context, backup.createdAt);

/// Local date and time of [time], in the user's clock format.
String backupTimeText(BuildContext context, DateTime time) {
  final local = time.toLocal();
  final localizations = MaterialLocalizations.of(context);
  final clock = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${localizations.formatShortDate(local)}, $clock';
}

/// Size in the largest unit that keeps the number readable.
String backupSizeLabel(int bytes) {
  const kilobyte = 1000;
  const megabyte = kilobyte * 1000;
  if (bytes < megabyte) return '${(bytes / kilobyte).ceil()} KB';
  return '${(bytes / megabyte).toStringAsFixed(1)} MB';
}

/// One stored backup with its time, size and actions.
class BackupTile extends StatelessWidget {
  const BackupTile({
    super.key,
    required this.backup,
    required this.isBusy,
    required this.onRestore,
    required this.onSaveCopy,
    required this.onDelete,
  });

  final BackupFile backup;

  /// Whether an action on this backup is running.
  final bool isBusy;
  final VoidCallback? onRestore;
  final VoidCallback? onSaveCopy;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const AppIconBadge(icon: Symbols.inventory_2_rounded),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      backupTimeLabel(context, backup),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      backupSizeLabel(backup.sizeInBytes),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (isBusy)
                const SizedBox.square(
                  dimension: AppSizes.minTapTarget,
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: ValueKey('backup-restore-${backup.name}'),
                    onPressed: onRestore,
                    icon: const Icon(Symbols.settings_backup_restore_rounded),
                    label: const Text('Restore'),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Save a copy',
                onPressed: onSaveCopy,
                icon: const Icon(Symbols.save_alt_rounded),
              ),
              IconButton(
                tooltip: 'Delete backup',
                onPressed: onDelete,
                icon: const Icon(Symbols.delete_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
