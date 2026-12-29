import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/glint_text.dart';
import '../../agent/models/agent_task_session_state.dart';

export '../../../shared/agent_status_display.dart' show toolActivityLabel;

/// One line such as "Working…" that opens to the steps behind it.
///
/// It has no frame of its own, so it reads as part of the conversation.
class ActivityDisclosure extends StatefulWidget {
  const ActivityDisclosure({
    super.key,
    required this.label,
    this.isWorking = false,
    this.events = const [],
    this.toolCalls = const [],
  });

  final String label;
  final bool isWorking;
  final List<AgentEvent> events;
  final List<AgentToolCall> toolCalls;

  @override
  State<ActivityDisclosure> createState() => _ActivityDisclosureState();
}

class _ActivityDisclosureState extends State<ActivityDisclosure> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium;
    final muted = theme.colorScheme.onSurfaceVariant;
    final canExpand = widget.events.isNotEmpty;
    final callsById = {for (final call in widget.toolCalls) call.id: call};
    // An action the user did not allow was stopped, it did not go wrong.
    String statusOf(AgentEvent event) =>
        event.eventType == AgentEventType.toolFinished &&
            _wasDenied(callsById[event.toolCallId])
        ? AgentEventStatus.cancelled
        : event.status;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: canExpand,
          expanded: canExpand ? _expanded : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.xs),
            onTap: canExpand
                ? () => setState(() => _expanded = !_expanded)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: widget.isWorking
                        ? GlintText(widget.label, style: style)
                        : Text(
                            widget.label,
                            style: style?.copyWith(color: muted),
                          ),
                  ),
                  if (canExpand) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Icon(
                      _expanded
                          ? Symbols.keyboard_arrow_down_rounded
                          : Symbols.chevron_right_rounded,
                      size: AppSizes.iconSm,
                      color: muted,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (_expanded)
          for (final (index, event) in widget.events.indexed)
            _ActivityRow(
              label: agentEventLabel(
                event.eventType,
                status: statusOf(event),
                toolName: callsById[event.toolCallId]?.toolName,
                description: event.description,
              ),
              color: eventStatusColor(
                AppStatusColors.of(context),
                statusOf(event),
              ),
              isLast: index == widget.events.length - 1,
            ),
      ],
    );
  }
}

/// The line for a task that is still running.
String liveActivityLabel(AgentSessionPhase phase) => switch (phase) {
  AgentSessionPhase.awaitingUnderstanding => 'Waiting for your review',
  AgentSessionPhase.awaitingPermission => 'Waiting for your permission',
  AgentSessionPhase.cancelling => 'Stopping…',
  _ => 'Working…',
};

/// The line for a task that ended. [elapsed] is how long it worked.
String finishedActivityLabel(
  String status,
  List<AgentToolCall> calls, {
  Duration? elapsed,
}) => switch (status) {
  AgentTaskStatus.completed when calls.any(_wasDenied) => 'Skipped',
  AgentTaskStatus.completed =>
    elapsed == null ? 'Done' : 'Worked for ${_formatElapsed(elapsed)}',
  AgentTaskStatus.cancelled => 'Stopped',
  AgentTaskStatus.interrupted => 'Interrupted',
  AgentTaskStatus.failed => 'Not finished',
  _ => 'Working…',
};

/// "8s", "1m 3s", or "1h 2m".
String _formatElapsed(Duration elapsed) {
  if (elapsed.inHours > 0) {
    return '${elapsed.inHours}h ${elapsed.inMinutes % 60}m';
  }
  if (elapsed.inMinutes > 0) {
    return '${elapsed.inMinutes}m ${elapsed.inSeconds % 60}s';
  }
  return '${elapsed.inSeconds < 1 ? 1 : elapsed.inSeconds}s';
}

bool _wasDenied(AgentToolCall? call) =>
    call?.approvalState == ApprovalState.denied;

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
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(label, style: theme.textTheme.bodySmall),
            ),
          ),
        ],
      ),
    );
  }
}
