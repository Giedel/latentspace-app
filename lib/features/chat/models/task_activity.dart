import 'dart:convert';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';

/// The saved steps behind one assistant message.
class TaskActivity {
  const TaskActivity({
    required this.status,
    this.goalOutcome,
    this.completedAt,
    this.events = const [],
    this.toolCalls = const [],
  });

  /// One of the values in `AgentTaskStatus`.
  final String status;

  /// One of the values in `GoalOutcome`, or null if nobody judged the task.
  final String? goalOutcome;
  final DateTime? completedAt;
  final List<AgentEvent> events;
  final List<AgentToolCall> toolCalls;

  /// How long the assistant worked on a message sent at [start], without the
  /// time it waited for the user's permission. Null while it is not finished.
  Duration? workedSince(DateTime start) {
    var worked = completedAt?.difference(start);
    if (worked == null) return null;
    final asked = <String?, DateTime>{};
    for (final event in events) {
      if (event.eventType == AgentEventType.permissionRequested) {
        asked[event.toolCallId] = event.startedAt;
      } else if (event.eventType == AgentEventType.permissionResolved) {
        final since = asked.remove(event.toolCallId);
        if (since != null) worked = worked! - event.startedAt.difference(since);
      }
    }
    return worked;
  }

  /// What the assistant said before it started, so the steps can be shown
  /// between that sentence and the outcome.
  String get introduction {
    for (final event in events) {
      final metadata = event.metadataJson;
      if (event.eventType != AgentEventType.taskStarted || metadata == null) {
        continue;
      }
      try {
        final decoded = jsonDecode(metadata);
        if (decoded case {AgentEventMetadata.introduction: final String text}) {
          return text;
        }
      } on FormatException {
        // Damaged metadata only costs the split between the two texts.
      }
    }
    return '';
  }
}
