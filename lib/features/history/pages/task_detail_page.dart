import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../agent/widgets/task_progress_timeline.dart';
import '../providers/history_providers.dart';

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
    final events = ref.watch(taskEventsProvider(task.id));
    final toolCalls = ref.watch(taskToolCallsProvider(task.id));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title?.trim().isNotEmpty == true
                      ? task.title!
                      : task.userRequest,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                StatusChip(
                  label: taskStatusLabel(task.status),
                  color: taskStatusColor(task.status),
                ),
                const SizedBox(height: 12),
                _detailRow('Workspace', task.workspaceLabel ?? '—'),
                _detailRow('Created', formatDateTime(task.createdAt)),
                if (task.startedAt != null)
                  _detailRow('Started', formatDateTime(task.startedAt!)),
                if (task.completedAt != null)
                  _detailRow('Finished', formatDateTime(task.completedAt!)),
                _detailRow('Attempts', task.attemptCount.toString()),
              ],
            ),
          ),
        ),
        if (task.errorDetails != null) ...[
          const SizedBox(height: 8),
          Card(
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                task.errorDetails!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ),
        ],
        if (task.resultPayload != null) ...[
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Result', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  SelectableText(task.resultPayload!),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        _SectionCard(
          title: 'Activity',
          child: events.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Text('Could not load activity: $error'),
            data: (items) => TaskProgressTimeline(events: items),
          ),
        ),
        const SizedBox(height: 8),
        _SectionCard(
          title: 'Tool calls',
          child: toolCalls.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Text('Could not load tool calls: $error'),
            data: (calls) {
              if (calls.isEmpty) {
                return const Text('No tool calls were made.');
              }
              return Column(
                children: [
                  for (final call in calls) _ToolCallRow(toolCall: call),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 90, child: Text(label)),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            child,
          ],
        ),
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
    final completed = toolCall.completedAt;
    final duration = completed != null
        ? '${completed.difference(toolCall.startedAt).inSeconds}s'
        : 'running';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  toolCall.toolName,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              StatusChip(
                label: toolRiskLabel(toolCall.riskLevel),
                color: toolRiskColor(toolCall.riskLevel),
              ),
              const SizedBox(width: 6),
              StatusChip(
                label: approvalStateLabel(toolCall.approvalState),
                color: approvalStateColor(toolCall.approvalState),
              ),
            ],
          ),
          Text(
            'Started ${formatDateTime(toolCall.startedAt)} · $duration',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (toolCall.errorDetails != null)
            Text(
              toolCall.errorDetails!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
    );
  }
}
