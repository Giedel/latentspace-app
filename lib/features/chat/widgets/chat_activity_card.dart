import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../../agent/models/cancellation_report.dart';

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

    return AppSurface(
      tone: AppSurfaceTone.plain,
      border: true,
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppIconBadge(
                icon: Symbols.smart_toy_rounded,
                size: 34,
                iconSize: AppSizes.iconSm,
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
              padding: const EdgeInsets.only(
                top: AppSpacing.sm,
                left: 2,
                right: AppSpacing.sm,
              ),
              child: Text(
                'Preparing the task…',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Column(
                children: [
                  for (var i = 0; i < state.events.length; i++)
                    _ActivityRow(
                      label: _eventLabel(state.events[i], callsById),
                      color: eventStatusColor(state.events[i].status),
                      isLast: i == state.events.length - 1,
                    ),
                ],
              ),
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
          if (state.cancellationReport != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _CancellationReportSection(report: state.cancellationReport!),
          ],
        ],
      ),
    );
  }
}

/// Safe, plain-language summary of a cancelled run's cleanup outcome.
class _CancellationReportSection extends StatelessWidget {
  const _CancellationReportSection({required this.report});

  final CancellationReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (report.tone) {
      CancellationReportTone.info => theme.colorScheme.onSurfaceVariant,
      CancellationReportTone.warning => Colors.orange,
      CancellationReportTone.problem => theme.colorScheme.error,
    };
    final icon = switch (report.tone) {
      CancellationReportTone.info => Symbols.info_rounded,
      CancellationReportTone.warning => Symbols.warning_amber_rounded,
      CancellationReportTone.problem => Symbols.error_outline_rounded,
    };

    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: AppSizes.iconSm, color: color),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  report.headline,
                  style: theme.textTheme.titleSmall?.copyWith(color: color),
                ),
              ),
            ],
          ),
          for (final line in report.lines)
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.xxs,
                left: AppSizes.iconSm + AppSpacing.xs,
              ),
              child: Text(line, style: theme.textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.label,
    required this.color,
    required this.isLast,
  });

  final String label;
  final Color color;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 6),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      width: 1.5,
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(
                right: AppSpacing.sm,
                bottom: AppSpacing.sm,
              ),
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
  final toolLabel = toolName == null ? 'the tool' : toolActivityLabel(toolName);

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

/// Human-readable activity label for a tool name.
///
/// Known filesystem tools keep their established labels. Every other tool is
/// humanized from its snake_case name, so future domain tools remain readable
/// without a hardcoded entry.
String toolActivityLabel(String toolName) {
  return switch (toolName) {
    'read_file' => 'reading a file',
    'create_file' => 'creating a file',
    'edit_file' => 'updating a file',
    'organize_files' => 'organizing files',
    'search_files' => 'searching files',
    'list_notes' => 'listing notes',
    'search_notes' => 'searching notes',
    'read_note' => 'reading a note',
    'create_note' => 'creating a note',
    'update_note' => 'updating a note',
    'delete_note' => 'deleting a note',
    _ => _humanizeToolName(toolName),
  };
}

String _humanizeToolName(String toolName) {
  final words = toolName
      .split(RegExp('[^A-Za-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .map((word) => word.toLowerCase())
      .toList(growable: false);
  if (words.isEmpty) return 'using a tool';
  return 'using ${words.join(' ')}';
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
