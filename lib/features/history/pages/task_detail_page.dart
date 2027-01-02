import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/tools/tool_outcome.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/friendly_time.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../agent/widgets/task_progress_timeline.dart';
import '../providers/history_providers.dart';
import '../widgets/recovery_card.dart';

/// Persisted detail view for a finished task.
///
/// Shows metadata, timeline, and tool risk/approval. It deliberately omits raw
/// model prompts, arguments, and results beyond the final answer.
class TaskDetailPage extends ConsumerWidget {
  const TaskDetailPage({super.key, required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taskAsync = ref.watch(taskByIdProvider(taskId));
    return Scaffold(
      appBar: AppBar(
        leading: DetailPane.leadingOf(context),
        title: const Text('Task Details'),
      ),
      body: taskAsync.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const SkeletonList(
          count: 3,
          lines: 3,
          label: 'Loading task details',
        ),
        error: (_, _) => LoadError(
          title: 'This task is unavailable',
          message:
              'Something went wrong while loading the task. Nothing was '
              'changed.',
          onRetry: () => ref.invalidate(taskByIdProvider(taskId)),
        ),
        data: (task) {
          if (task == null) {
            return const Center(
              child: EmptyState(
                icon: Symbols.search_off_rounded,
                title: 'Task not found',
                message: 'It may have been removed from your history.',
              ),
            );
          }
          return _TaskDetails(task: task);
        },
      ),
    );
  }
}

class _TaskDetails extends ConsumerWidget {
  const _TaskDetails({required this.task});

  final AgentTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final events = ref.watch(taskEventsProvider(task.id));
    final toolCalls = ref.watch(taskToolCallsProvider(task.id));
    final recovery = ref.watch(taskRecoveryAssessmentProvider(task.id));

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xxxl,
      ),
      children: [
        AppReveal(child: _TaskHeader(task: task)),
        RecoveryCard(taskId: task.id, assessment: recovery),
        if (task.errorDetails != null) ...[
          const SizedBox(height: AppSpacing.md),
          AppSurface(
            tone: AppSurfaceTone.raised,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Symbols.error_outline_rounded,
                  color: colors.error,
                  size: AppSizes.iconMd,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    task.errorDetails!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (task.resultPayload != null) ...[
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: 'Result'),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: SelectableText(
              task.resultPayload!,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: 'Activity'),
        AppSurface(
          tone: AppSurfaceTone.plain,
          border: true,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: events.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const AppSkeleton(
              label: 'Loading activity',
              child: SkeletonLines(count: 3),
            ),
            error: (_, _) => _SectionError(
              message: 'The activity could not be loaded. Nothing was changed.',
              onRetry: () => ref.invalidate(taskEventsProvider(task.id)),
            ),
            data: (items) => TaskProgressTimeline(
              events: items,
              toolCalls: toolCalls.asData?.value ?? const [],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: 'Tool calls'),
        AppSurface(
          tone: AppSurfaceTone.plain,
          border: true,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: toolCalls.when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const AppSkeleton(
              label: 'Loading tool calls',
              child: SkeletonLines(count: 3),
            ),
            error: (_, _) => _SectionError(
              message:
                  'The tool calls could not be loaded. Nothing was changed.',
              onRetry: () => ref.invalidate(taskToolCallsProvider(task.id)),
            ),
            data: (calls) {
              if (calls.isEmpty) {
                return Text(
                  'No tool calls were made.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < calls.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.md,
                        ),
                        child: const Divider(),
                      ),
                    _ToolCallRow(toolCall: calls[i]),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A failed section inside the task details; the rest stays usable.
class _SectionError extends StatelessWidget {
  const _SectionError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
        const SizedBox(width: AppSpacing.sm),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    );
  }
}

class _TaskHeader extends StatelessWidget {
  const _TaskHeader({required this.task});

  final AgentTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            task.title?.trim().isNotEmpty == true ? task.title! : 'Agent Task',
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          StatusChip(
            label: historyTaskLabel(task.status, task.goalOutcome),
            color: historyTaskColor(
              AppStatusColors.of(context),
              task.status,
              task.goalOutcome,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            spacing: AppSpacing.xl,
            runSpacing: AppSpacing.lg,
            children: [
              _MetaItem(label: 'Workspace', value: task.workspaceLabel ?? '—'),
              _MetaItem(label: 'Created', value: fullTimestamp(task.createdAt)),
              if (task.startedAt != null)
                _MetaItem(
                  label: 'Started',
                  value: fullTimestamp(task.startedAt!),
                ),
              if (task.completedAt != null)
                _MetaItem(
                  label: 'Finished',
                  value: fullTimestamp(task.completedAt!),
                ),
              _MetaItem(label: 'Attempts', value: task.attemptCount.toString()),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Raw prompts and tool arguments are never shown here.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  const _MetaItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 10,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(value, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _ToolCallRow extends StatelessWidget {
  const _ToolCallRow({required this.toolCall});

  final AgentToolCall toolCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColors = AppStatusColors.of(context);
    final callOutcome = outcomeOf(toolCall.resultJson);
    final completed = toolCall.completedAt;
    final duration = completed != null
        ? '${completed.difference(toolCall.startedAt).inSeconds}s'
        : 'running';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          sanitizeToolNameForMessage(toolCall.toolName),
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (callOutcome != null)
              StatusChip(
                label: executionOutcomeLabel(
                  callOutcome.outcome,
                  confirmation: callOutcome.confirmation,
                ),
                color: executionOutcomeColor(
                  statusColors,
                  callOutcome.outcome,
                  confirmation: callOutcome.confirmation,
                ),
              ),
            StatusChip(
              label: toolRiskLabel(toolCall.riskLevel),
              color: toolRiskColor(statusColors, toolCall.riskLevel),
            ),
            StatusChip(
              label: approvalStateLabel(toolCall.approvalState),
              color: approvalStateColor(statusColors, toolCall.approvalState),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Started ${fullTimestamp(toolCall.startedAt)} · $duration',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (toolCall.errorDetails != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              toolCall.errorDetails!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
      ],
    );
  }
}
