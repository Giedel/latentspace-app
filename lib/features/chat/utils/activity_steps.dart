import 'dart:convert';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/ai/agent/tools/scheduling/scheduling_tool_support.dart';
import '../../../core/ai/agent/tools/tool_outcome.dart';
import '../../../core/database/app_database.dart';
import '../../../core/finance/money.dart';
import '../../../shared/agent_status_display.dart';

/// One action the assistant took, as shown to the user.
class ActivityStep {
  const ActivityStep({required this.label, required this.status, this.detail});

  /// What the assistant called it. Says what it meant to do.
  final String label;

  /// One of the values in `AgentEventStatus`.
  final String status;

  /// What really happened, taken from the saved result and never from the
  /// assistant's words.
  final String? detail;
}

/// The actions behind an answer, in the order they ran.
List<ActivityStep> activitySteps(
  List<AgentEvent> events,
  List<AgentToolCall> calls,
) {
  final callsById = {for (final call in calls) call.id: call};
  final labels = <String, String?>{};
  final statuses = <String, String>{};
  for (final event in events) {
    final id = event.toolCallId;
    if (id == null || !callsById.containsKey(id)) continue;
    labels[id] ??= _activityIn(event.metadataJson);
    statuses[id] ??= AgentEventStatus.running;
    if (event.eventType == AgentEventType.toolFinished) {
      statuses[id] = event.status;
    }
  }
  return [
    for (final MapEntry(key: id, value: status) in statuses.entries)
      if (callsById[id] case final call?)
        ActivityStep(
          label: stepLabel(call.toolName, labels[id])!,
          // An action the user did not allow was stopped, it did not go wrong.
          status: _wasDenied(call) ? AgentEventStatus.cancelled : status,
          detail: _detailOf(call, status),
        ),
  ];
}

bool _wasDenied(AgentToolCall call) =>
    call.approvalState == ApprovalState.denied;

String? _activityIn(String? metadata) =>
    switch (_decoded(metadata)[AgentEventMetadata.activity]) {
      final String text when text.isNotEmpty => text,
      _ => null,
    };

Map<String, Object?> _decoded(String? json) {
  if (json == null) return const {};
  try {
    final value = jsonDecode(json);
    return value is Map<String, Object?> ? value : const {};
  } on FormatException {
    // Damaged data only costs the detail.
    return const {};
  }
}

String? _detailOf(AgentToolCall call, String status) {
  if (_wasDenied(call)) return 'You did not allow this';
  final result = _decoded(call.resultJson);
  return switch (status) {
    AgentEventStatus.running => null,
    AgentEventStatus.cancelled => 'Stopped',
    AgentEventStatus.failed => _failureIn(result['error_code']),
    _ when call.riskLevel == ToolRisk.safe => switch (result['count']) {
      0 => 'Nothing found',
      final int count => '$count found',
      _ => null,
    },
    _ => _changeIn(result),
  };
}

/// Results from before the outcomes were stored also have a code.
String _failureIn(Object? code) => switch (ExecutionOutcome.fromWire(code)) {
  ExecutionOutcome.invalidArguments => 'Did not work: the details were wrong',
  ExecutionOutcome.unclearTarget => 'Not done: it was not clear which one',
  ExecutionOutcome.unavailable => 'Did not work: this is not available',
  ExecutionOutcome.notRun => 'Not done',
  ExecutionOutcome.alreadyDone => 'Was already done',
  ExecutionOutcome.outcomeUnknown =>
    'Reported an error. It may have been saved',
  _ when code == _formerUnavailable => 'Did not work: this is not available',
  _ => 'Did not work',
};

const _formerUnavailable = 'unknown_tool';

const _changes = {
  'created': 'Added',
  'overwritten': 'Replaced',
  'updated': 'Changed',
  'completed': 'Finished',
  'deleted': 'Deleted',
};

/// "Added Dentist, Fri 2 Jan, 16:00".
String? _changeIn(Map<String, Object?> result) {
  final change = [
    for (final MapEntry(:key, :value) in _changes.entries)
      if (result[key] == true) value,
  ].firstOrNull;
  if (change == null) return null;
  final item = [
    for (final key in const ['title', 'name', 'path', 'note'])
      if (result[key] case final String text when text.trim().isNotEmpty)
        text.trim(),
    ?_amountIn(result),
    for (final key in const ['start_at', 'trigger_at', 'due_at'])
      if (DateTime.tryParse('${result[key]}') case final time?)
        SchedulingToolSupport.describeLocalTime(time),
    if (result['occurred_on'] case final String day) day,
  ].join(', ');
  return item.isEmpty ? change : '$change $item';
}

String? _amountIn(Map<String, Object?> result) => switch (result) {
  {'amount_minor': final int amount, 'currency': final String currency}
      when Money.isWellFormedCurrency(currency) =>
    Money(minorUnits: amount, currency: currency).format(),
  _ => null,
};
