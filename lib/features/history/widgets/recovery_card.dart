import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/reversal/recovery_assessment.dart';
import '../../../core/reversal/reversal_service.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../providers/history_providers.dart';

/// Recovery summary for one task with an explicit retry action.
///
/// Recovery is never automatic. The retry control appears only while
/// preserved entries (`failed` or `reversing`) remain, asks for confirmation,
/// and reports only the verified counters returned by the recovery service.
class RecoveryCard extends ConsumerStatefulWidget {
  const RecoveryCard({
    super.key,
    required this.taskId,
    required this.assessment,
  });

  final String taskId;
  final AsyncValue<TaskRecoveryAssessment?> assessment;

  @override
  ConsumerState<RecoveryCard> createState() => _RecoveryCardState();
}

class _RecoveryCardState extends ConsumerState<RecoveryCard> {
  bool _running = false;
  String? _summary;

  @override
  void didUpdateWidget(RecoveryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId) {
      _running = false;
      _summary = null;
    }
  }

  Future<void> _retryRecovery() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Retry recovery?'),
        content: const Text(
          'LatentSpace will try to undo the remaining actions of this task. '
          'Actions that cannot be undone safely are kept, and anything you '
          'changed since the task is never overwritten.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep as is'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Retry recovery'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _running = true;
      _summary = null;
    });

    String summary;
    try {
      final service = await ref.read(taskRecoveryServiceProvider.future);
      final result = await service.recoverTaskActions(taskId: widget.taskId);
      summary = _describe(result);
    } catch (_) {
      summary = 'Recovery could not run. Nothing was reported as undone.';
    }
    if (!mounted) return;
    ref.invalidate(taskRecoveryAssessmentProvider(widget.taskId));
    setState(() {
      _running = false;
      _summary = summary;
    });
  }

  /// Describes only verified counters; it never claims more than was proven.
  String _describe(ReversalSummary result) {
    final parts = <String>[
      if (result.reversed > 0)
        result.reversed == 1
            ? '1 action was undone.'
            : '${result.reversed} actions were undone.',
      if (result.skipped > 0)
        result.skipped == 1
            ? '1 action was kept.'
            : '${result.skipped} actions were kept.',
      if (result.failed > 0)
        result.failed == 1
            ? '1 action could not be undone.'
            : '${result.failed} actions could not be undone.',
      if (result.unresolved > 0)
        result.unresolved == 1
            ? '1 action remains unresolved.'
            : '${result.unresolved} actions remain unresolved.',
    ];
    if (parts.isEmpty) return 'No preserved actions needed recovery.';
    return 'Recovery finished: ${parts.join(' ')}';
  }

  @override
  Widget build(BuildContext context) {
    return widget.assessment.when(
      loading: () => const SizedBox.shrink(),
      error: (error, stackTrace) => const _RecoveryError(),
      data: (value) {
        if (value == null || !value.hasRecoveryData) {
          return const SizedBox.shrink();
        }
        final canRetry = value.failedCount > 0 || value.reversingCount > 0;
        return _RecoveryDetails(
          assessment: value,
          running: _running,
          summary: _summary,
          onRetry: canRetry && !_running ? _retryRecovery : null,
        );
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
  const _RecoveryDetails({
    required this.assessment,
    required this.running,
    required this.summary,
    required this.onRetry,
  });

  final TaskRecoveryAssessment assessment;
  final bool running;
  final String? summary;
  final VoidCallback? onRetry;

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
        AppStatusColors.of(context).warning,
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
            if (assessment.hasUncertainActions) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Outcome uncertain: this task was interrupted before pending '
                'actions were confirmed. Do not repeat them blindly.',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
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
            if (summary != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(summary!, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (onRetry != null)
              FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Symbols.refresh_rounded),
                label: const Text('Retry recovery'),
              )
            else if (running)
              Row(
                children: [
                  const SizedBox(
                    width: AppSizes.iconSm,
                    height: AppSizes.iconSm,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Recovery is running...',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              )
            else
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
        assessment.hasUncertainActions
            ? (assessment.pendingCount == 1
                  ? '1 action has an uncertain outcome after interruption.'
                  : '${assessment.pendingCount} actions have an uncertain '
                        'outcome after interruption.')
            : (assessment.pendingCount == 1
                  ? '1 action is waiting to be undone.'
                  : '${assessment.pendingCount} actions are waiting to be '
                        'undone.'),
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
