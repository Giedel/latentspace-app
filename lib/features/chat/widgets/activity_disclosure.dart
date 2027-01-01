import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/glint_text.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../utils/activity_steps.dart';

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
    final steps = activitySteps(widget.events, widget.toolCalls);
    final canExpand = steps.isNotEmpty;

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
          for (final (index, step) in steps.indexed)
            _ActivityRow(
              step: step,
              color: eventStatusColor(AppStatusColors.of(context), step.status),
              isLast: index == steps.length - 1,
            ),
      ],
    );
  }
}

/// The line for a task that is still running. [activity] is what the assistant
/// calls the step it is at.
String liveActivityLabel(AgentSessionPhase phase, [String? activity]) =>
    switch (phase) {
      AgentSessionPhase.awaitingPermission => 'Waiting for your permission',
      AgentSessionPhase.cancelling => 'Stopping…',
      _ when activity == null => 'Working…',
      _ =>
        activity.endsWith('…')
            ? activity
            : '${activity.replaceFirst(RegExp(r'[.\s]+$'), '')}…',
    };

/// The line for a task that ended. [elapsed] is how long it worked.
///
/// It depends only on what is stored: [status] and [goalOutcome], which is null
/// for a task from before goals were judged. Such a task keeps its old line.
String finishedActivityLabel(
  String status,
  List<AgentToolCall> calls, {
  required String? goalOutcome,
  Duration? elapsed,
}) {
  final time = elapsed == null ? null : _formatElapsed(elapsed);
  final isCompleted = status == AgentTaskStatus.completed;
  if (isCompleted || status == AgentTaskStatus.failed) {
    return switch (taskResult(status, goalOutcome)) {
      TaskResult.done => time == null ? 'Done' : 'Worked for $time',
      TaskResult.lookedUp => time == null ? 'Looked up' : 'Looked up in $time',
      TaskResult.nothingChanged => 'Nothing changed yet',
      TaskResult.notFinished => 'Not finished',
      TaskResult.partlyDone => 'Partly done',
      TaskResult.notDone => 'Not done',
      TaskResult.unconfirmed => 'Could not be confirmed',
      null when isCompleted && calls.any(_wasDenied) => 'Skipped',
      null when isCompleted => time == null ? 'Done' : 'Worked for $time',
      null => 'Not finished',
    };
  }
  return switch (status) {
    AgentTaskStatus.cancelled => 'Stopped',
    AgentTaskStatus.interrupted => 'Interrupted',
    _ => 'Working…',
  };
}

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
    required this.step,
    required this.color,
    required this.isLast,
  });

  final ActivityStep step;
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(step.label, style: theme.textTheme.bodySmall),
                  if (step.detail case final detail?)
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
