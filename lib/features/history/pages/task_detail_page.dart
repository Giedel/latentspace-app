import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/tools/tool_outcome.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/status_chip.dart';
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
      appBar: AppBar(title: const Text('Task Details')),
      body: taskAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Could not load task: $error')),
        data: (task) {
          if (task == null) {
            return const Center(child: Text('Task not found.'));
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
                      color: colors.onErrorContainer,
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
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (error, _) => Text('Could not load activity: $error'),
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
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (error, _) => Text('Could not load tool calls: $error'),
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
            label: taskStatusLabel(task.status),
            color: taskStatusColor(task.status),
          ),
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            spacing: AppSpacing.xl,
            runSpacing: AppSpacing.lg,
            children: [
              _MetaItem(label: 'Workspace', value: task.workspaceLabel ?? '—'),
              _MetaItem(
                label: 'Created',
                value: formatDateTime(task.createdAt),
              ),
              if (task.startedAt != null)
                _MetaItem(
                  label: 'Started',
                  value: formatDateTime(task.startedAt!),
                ),
              if (task.completedAt != null)
                _MetaItem(
                  label: 'Finished',
                  value: formatDateTime(task.completedAt!),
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
                    letterSpacing: 0.1,
                    fontWeight: FontWeight.w500,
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
            StatusChip(
              label: toolRiskLabel(toolCall.riskLevel),
              color: toolRiskColor(toolCall.riskLevel),
            ),
            StatusChip(
              label: approvalStateLabel(toolCall.approvalState),
              color: approvalStateColor(toolCall.approvalState),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Started ${formatDateTime(toolCall.startedAt)} · $duration',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            letterSpacing: 0.1,
            fontWeight: FontWeight.w500,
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
