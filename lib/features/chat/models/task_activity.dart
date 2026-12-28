import 'dart:convert';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/database/app_database.dart';

/// The saved steps behind one assistant message.
class TaskActivity {
  const TaskActivity({
    required this.status,
    this.events = const [],
    this.toolCalls = const [],
  });

  /// One of the values in `AgentTaskStatus`.
  final String status;
  final List<AgentEvent> events;
  final List<AgentToolCall> toolCalls;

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
