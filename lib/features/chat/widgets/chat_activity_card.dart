import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../agent/models/agent_task_session_state.dart';

import 'package:material_symbols_icons/symbols.dart';

/// A compact, human-readable view of a live Agent Task inside Chat.
///
/// Raw tool identifiers are translated into user-facing activity labels.
class ChatActivityCard extends StatelessWidget {
  const ChatActivityCard({
    super.key,
    required this.state,
    required this.onCancel,
  });

  final AgentTaskSessionState state;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = state.taskStatus;
    final label = status != null
        ? taskStatusLabel(status)
        : _phaseLabel(state.phase);
    final color = status != null
        ? taskStatusColor(status)
        : _phaseColor(state.phase);
    final callsById = {for (final call in state.toolCalls) call.id: call};
    final isCancelling = state.phase == AgentSessionPhase.cancelling;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.smart_toy_rounded,
                size: AppSizes.iconMd,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Agent activity',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              StatusChip(label: label, color: color),
              if (state.phase.isActive)
                IconButton(
                  tooltip: isCancelling ? 'Cancelling' : 'Stop task',
                  visualDensity: VisualDensity.compact,
                  onPressed: isCancelling ? null : onCancel,
                  icon: const Icon(Symbols.stop_circle_rounded),
                )
              else
                const SizedBox(width: AppSpacing.sm),
            ],
          ),
          if (state.events.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                'Preparing the task…',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final event in state.events)
              _ActivityRow(
                label: _eventLabel(event, callsById),
                color: eventStatusColor(event.status),
              ),
          if (state.phase == AgentSessionPhase.failed &&
              state.errorMessage != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Text(
                state.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Icon(Symbols.circle, size: 6, color: color),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Text(label, style: theme.textTheme.bodySmall),
            ),
          ),
        ],
      ),
    );
  }
}

String _eventLabel(AgentEvent event, Map<String, AgentToolCall> callsById) {
  final toolName = event.toolCallId == null
      ? null
      : callsById[event.toolCallId]?.toolName;
  final toolLabel = toolName == null ? 'the tool' : _toolLabel(toolName);

  return switch (event.eventType) {
    AgentEventType.taskStarted => 'Working on your request',
    AgentEventType.toolStarted => '${_gerund(toolLabel)}…',
    AgentEventType.toolFinished =>
      event.status == AgentEventStatus.failed
          ? 'Could not finish ${_gerund(toolLabel).toLowerCase()}'
          : 'Finished ${_gerund(toolLabel).toLowerCase()}',
    AgentEventType.permissionRequested => 'Waiting for your permission',
    AgentEventType.permissionResolved => 'Permission decision recorded',
    AgentEventType.taskCompleted => 'Task finished',
    AgentEventType.taskFailed => 'Task failed',
    AgentEventType.taskCancelled => 'Task cancelled',
    AgentEventType.taskInterrupted => 'Task interrupted',
    AgentEventType.taskRetryInitiated => 'Retrying the task',
    _ => event.description,
  };
}

String _toolLabel(String toolName) {
  return switch (toolName) {
    'read_file' => 'reading a file',
    'create_file' => 'creating a file',
    'edit_file' => 'updating a file',
    'organize_files' => 'organizing files',
    'search_files' => 'searching files',
    _ => 'using a tool',
  };
}

String _gerund(String label) {
  if (label.isEmpty) return 'Working';
  return '${label[0].toUpperCase()}${label.substring(1)}';
}

String _phaseLabel(AgentSessionPhase phase) {
  return switch (phase) {
    AgentSessionPhase.idle => 'Idle',
    AgentSessionPhase.submitting => 'Starting',
    AgentSessionPhase.awaitingUnderstanding => 'Awaiting review',
    AgentSessionPhase.running => 'Running',
    AgentSessionPhase.awaitingPermission => 'Waiting for permission',
    AgentSessionPhase.cancelling => 'Cancelling',
    AgentSessionPhase.completed => 'Completed',
    AgentSessionPhase.failed => 'Failed',
    AgentSessionPhase.cancelled => 'Cancelled',
  };
}

Color _phaseColor(AgentSessionPhase phase) {
  return switch (phase) {
    AgentSessionPhase.completed => Colors.green,
    AgentSessionPhase.running || AgentSessionPhase.submitting => Colors.blue,
    AgentSessionPhase.awaitingUnderstanding ||
    AgentSessionPhase.awaitingPermission => Colors.orange,
    AgentSessionPhase.cancelling => Colors.orange,
    AgentSessionPhase.failed => Colors.red,
    AgentSessionPhase.cancelled => Colors.grey,
    AgentSessionPhase.idle => Colors.blueGrey,
  };
}
