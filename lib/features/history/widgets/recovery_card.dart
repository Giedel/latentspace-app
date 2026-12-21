import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/reversal/recovery_assessment.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';

/// Read-only recovery summary for one task.
///
/// It offers no actions: no retry, dismissal, cleanup, or accept-and-discard.
class RecoveryCard extends StatelessWidget {
  const RecoveryCard({super.key, required this.assessment});

  final AsyncValue<TaskRecoveryAssessment?> assessment;

  @override
  Widget build(BuildContext context) {
    return assessment.when(
      loading: () => const SizedBox.shrink(),
      error: (error, stackTrace) => const _RecoveryError(),
      data: (value) {
        if (value == null || !value.hasRecoveryData) {
          return const SizedBox.shrink();
        }
        return _RecoveryDetails(assessment: value);
      },
    );
  }
}

class _RecoveryError extends StatelessWidget {
  const _RecoveryError();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        children: [
          Icon(
            Symbols.error_outline_rounded,
            size: AppSizes.iconMd,
            color: theme.colorScheme.error,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Recovery status could not be loaded.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecoveryDetails extends StatelessWidget {
  const _RecoveryDetails({required this.assessment});

  final TaskRecoveryAssessment assessment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (title, icon, color) = switch (assessment.state) {
      RecoveryState.blocked => (
        'Recovery is blocked',
        Symbols.error_outline_rounded,
        colors.error,
      ),
      RecoveryState.interrupted => (
        'Recovery was interrupted',
        Symbols.pause_circle_outline_rounded,
        Colors.orange,
      ),
      RecoveryState.pending => (
        'Recovery is pending',
        Symbols.schedule_rounded,
        colors.primary,
      ),
      RecoveryState.complete => (
        'No recovery is pending',
        Symbols.check_circle_outline_rounded,
        colors.onSurfaceVariant,
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: AppSurface(
        tone: AppSurfaceTone.plain,
        border: true,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: AppSizes.iconMd, color: color),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(color: color),
                  ),
                ),
              ],
            ),
            for (final line in [..._entryLines(), ..._snapshotLines()]) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(line, style: theme.textTheme.bodySmall),
            ],
            if (assessment.safeMessages.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Kept actions reported:',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              for (final message in assessment.safeMessages) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(message, style: theme.textTheme.bodySmall),
              ],
            ],
            if (assessment.state != RecoveryState.complete) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Unresolved records are preserved.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(
              'No automatic recovery is available for this task.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _entryLines() {
    return [
      if (assessment.pendingCount > 0)
        assessment.pendingCount == 1
            ? '1 action is waiting to be undone.'
            : '${assessment.pendingCount} actions are waiting to be undone.',
      if (assessment.reversingCount > 0)
        assessment.reversingCount == 1
            ? '1 action was interrupted while being undone.'
            : '${assessment.reversingCount} actions were interrupted while '
                  'being undone.',
      if (assessment.failedCount > 0)
        assessment.failedCount == 1
            ? '1 action could not be undone.'
            : '${assessment.failedCount} actions could not be undone.',
      if (assessment.skippedCount > 0)
        assessment.skippedCount == 1
            ? '1 resolved action.'
            : '${assessment.skippedCount} resolved actions.',
    ];
  }

  List<String> _snapshotLines() {
    final lines = <String>[];
    final required = assessment.unrestoredSnapshotRows;
    if (required > 0) {
      final parts = <String>['$required required'];
      if (assessment.missingSnapshotFiles > 0) {
        parts.add('${assessment.missingSnapshotFiles} missing');
      }
      if (assessment.unknownSnapshotFiles > 0) {
        parts.add('${assessment.unknownSnapshotFiles} could not be checked');
      }
      lines.add('Saved file backups: ${parts.join(', ')}.');
    }
    final restored = assessment.restoredSnapshotRows;
    if (restored > 0) {
      lines.add(
        restored == 1
            ? '1 saved file backup was already restored.'
            : '$restored saved file backups were already restored.',
      );
    }
    return lines;
  }
}
