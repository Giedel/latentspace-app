import 'package:material_ui/material_ui.dart';

import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/status_chip.dart';
import '../models/agent_task_session_state.dart';
import 'task_progress_timeline.dart';

/// Live task status, real activity timeline, and cancellation control.
class TaskProgressSection extends StatelessWidget {
  const TaskProgressSection({
    super.key,
    required this.state,
    required this.onCancel,
  });

  final AgentTaskSessionState state;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final persistedStatus = state.taskStatus;
    final statusLabel = persistedStatus != null
        ? taskStatusLabel(persistedStatus)
        : _phaseLabel(state.phase);
    final statusColor = persistedStatus != null
        ? taskStatusColor(persistedStatus)
        : _phaseColor(state.phase);
    final isCancelling = state.phase == AgentSessionPhase.cancelling;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Task progress', style: theme.textTheme.titleMedium),
                const Spacer(),
                StatusChip(label: statusLabel, color: statusColor),
                if (state.phase.isActive) ...[
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: isCancelling ? null : onCancel,
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: Text(isCancelling ? 'Cancelling…' : 'Cancel'),
                  ),
                ],
              ],
            ),
            if (state.toolCalls.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Tool activity', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final call in state.toolCalls)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          call.toolName,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      StatusChip(
                        label: toolRiskLabel(call.riskLevel),
                        color: toolRiskColor(call.riskLevel),
                      ),
                      const SizedBox(width: 6),
                      StatusChip(
                        label: approvalStateLabel(call.approvalState),
                        color: approvalStateColor(call.approvalState),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            TaskProgressTimeline(events: state.events),
          ],
        ),
      ),
    );
  }
}

String _phaseLabel(AgentSessionPhase phase) {
  switch (phase) {
    case AgentSessionPhase.idle:
      return 'Idle';
    case AgentSessionPhase.submitting:
      return 'Starting…';
    case AgentSessionPhase.awaitingUnderstanding:
      return 'Awaiting your review';
    case AgentSessionPhase.running:
      return 'Running';
    case AgentSessionPhase.awaitingPermission:
      return 'Waiting for permission';
    case AgentSessionPhase.cancelling:
      return 'Cancelling…';
    case AgentSessionPhase.completed:
      return 'Completed';
    case AgentSessionPhase.failed:
      return 'Failed';
    case AgentSessionPhase.cancelled:
      return 'Cancelled';
  }
}

Color _phaseColor(AgentSessionPhase phase) {
  switch (phase) {
    case AgentSessionPhase.completed:
      return Colors.green;
    case AgentSessionPhase.running:
    case AgentSessionPhase.submitting:
      return Colors.blue;
    case AgentSessionPhase.awaitingUnderstanding:
    case AgentSessionPhase.awaitingPermission:
      return Colors.orange;
    case AgentSessionPhase.failed:
      return Colors.red;
    case AgentSessionPhase.idle:
    case AgentSessionPhase.cancelling:
    case AgentSessionPhase.cancelled:
      return Colors.grey;
  }
}
