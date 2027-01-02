import 'package:material_ui/material_ui.dart';

import '../core/ai/agent/agent_status.dart';
import '../core/ai/agent/gateway/action_directory.dart';
import '../core/ai/agent/tools/tool_outcome.dart';
import '../core/theme/app_status_colors.dart';

/// Shared, presentation-only helpers for agent status values.
///
/// These map persisted constants to human labels and consistent colors. They
/// never change task state.
String taskStatusLabel(String status) {
  switch (status) {
    case AgentTaskStatus.queued:
      return 'Queued';
    case AgentTaskStatus.running:
      return 'Running';
    case AgentTaskStatus.waitingPermission:
      return 'Waiting for permission';
    case AgentTaskStatus.completed:
      return 'Completed';
    case AgentTaskStatus.failed:
      return 'Failed';
    case AgentTaskStatus.interrupted:
      return 'Interrupted';
    case AgentTaskStatus.cancelled:
      return 'Cancelled';
    default:
      return status;
  }
}

/// How a finished task is called, in the chat and in Task History.
enum TaskResult {
  done,
  lookedUp,
  nothingChanged,
  notFinished,
  partlyDone,
  notDone,
  unconfirmed,
}

/// What [status] completed or failed and the stored [goalOutcome] say together.
///
/// Null for a task from before goals were judged, which nobody judges later.
TaskResult? taskResult(String status, String? goalOutcome) {
  if (goalOutcome == null) return null;
  final isCompleted = status == AgentTaskStatus.completed;
  return switch (GoalOutcome.fromWire(goalOutcome)) {
    GoalOutcome.allConfirmed when isCompleted => TaskResult.done,
    GoalOutcome.lookedUp when isCompleted => TaskResult.lookedUp,
    GoalOutcome.noChange =>
      isCompleted ? TaskResult.nothingChanged : TaskResult.notFinished,
    GoalOutcome.partial => TaskResult.partlyDone,
    GoalOutcome.notAchieved => TaskResult.notDone,
    // Also a contradiction, or a value from a newer version.
    _ => TaskResult.unconfirmed,
  };
}

Color taskStatusColor(AppStatusColors colors, String status) {
  return switch (status) {
    AgentTaskStatus.completed => colors.success,
    AgentTaskStatus.running => colors.info,
    AgentTaskStatus.waitingPermission ||
    AgentTaskStatus.interrupted => colors.warning,
    AgentTaskStatus.failed => colors.danger,
    _ => colors.neutral,
  };
}

/// Task History label for [status] and persisted [goalOutcome].
///
/// Tasks from before `goal_outcome` existed (`null`) keep their original
/// [taskStatusLabel] untouched.
String historyTaskLabel(String status, String? goalOutcome) {
  if (status != AgentTaskStatus.completed && status != AgentTaskStatus.failed) {
    return taskStatusLabel(status);
  }
  return switch (taskResult(status, goalOutcome)) {
    TaskResult.done => 'Done',
    TaskResult.lookedUp => 'Looked up',
    TaskResult.nothingChanged => 'Nothing changed yet',
    TaskResult.notFinished => 'Failed',
    TaskResult.partlyDone => 'Partly done',
    TaskResult.notDone => 'Not done',
    TaskResult.unconfirmed => 'Could not be confirmed',
    null => taskStatusLabel(status),
  };
}

/// Task History status color for [status] and persisted [goalOutcome].
Color historyTaskColor(
  AppStatusColors colors,
  String status,
  String? goalOutcome,
) {
  if (status != AgentTaskStatus.completed && status != AgentTaskStatus.failed) {
    return taskStatusColor(colors, status);
  }
  return switch (taskResult(status, goalOutcome)) {
    TaskResult.done => colors.success,
    TaskResult.lookedUp || TaskResult.nothingChanged => colors.neutral,
    TaskResult.partlyDone || TaskResult.unconfirmed => colors.warning,
    TaskResult.notDone => colors.danger,
    TaskResult.notFinished || null => taskStatusColor(colors, status),
  };
}

/// User-facing label for a persisted call [outcome] and optional [confirmation].
String executionOutcomeLabel(
  ExecutionOutcome outcome, {
  Confirmation? confirmation,
}) {
  return switch (outcome) {
    ExecutionOutcome.succeeded => switch (confirmation) {
      Confirmation.incomplete => 'Partly done',
      Confirmation.unconfirmed => 'Unconfirmed',
      Confirmation.confirmed || null => 'Done',
    },
    ExecutionOutcome.invalidArguments => 'Refused',
    ExecutionOutcome.unclearTarget => 'Unclear item',
    ExecutionOutcome.unavailable => 'Unavailable',
    ExecutionOutcome.permissionDenied => 'Permission denied',
    ExecutionOutcome.notRun => 'Skipped',
    ExecutionOutcome.alreadyDone => 'Already done',
    ExecutionOutcome.executionFailed ||
    ExecutionOutcome.temporaryFailure => 'Failed',
    ExecutionOutcome.outcomeUnknown => 'Could not be confirmed',
    ExecutionOutcome.cancelled => 'Cancelled',
  };
}

/// Semantic color for a persisted call [outcome] and optional [confirmation].
Color executionOutcomeColor(
  AppStatusColors colors,
  ExecutionOutcome outcome, {
  Confirmation? confirmation,
}) {
  return switch (outcome) {
    ExecutionOutcome.succeeded => switch (confirmation) {
      Confirmation.incomplete || Confirmation.unconfirmed => colors.warning,
      Confirmation.confirmed || null => colors.success,
    },
    ExecutionOutcome.executionFailed ||
    ExecutionOutcome.temporaryFailure ||
    ExecutionOutcome.permissionDenied => colors.danger,
    ExecutionOutcome.outcomeUnknown ||
    ExecutionOutcome.invalidArguments ||
    ExecutionOutcome.unclearTarget ||
    ExecutionOutcome.unavailable => colors.warning,
    ExecutionOutcome.notRun ||
    ExecutionOutcome.alreadyDone ||
    ExecutionOutcome.cancelled => colors.neutral,
  };
}

String toolRiskLabel(String risk) {
  switch (risk) {
    case ToolRisk.safe:
      return 'Safe';
    case ToolRisk.change:
      return 'Change';
    case ToolRisk.destructive:
      return 'Destructive';
    case ToolRisk.sensitive:
      return 'Sensitive';
    case ToolRisk.external:
      return 'External';
    default:
      return risk;
  }
}

Color toolRiskColor(AppStatusColors colors, String risk) {
  return switch (risk) {
    ToolRisk.safe => colors.success,
    ToolRisk.change || ToolRisk.external => colors.info,
    ToolRisk.sensitive => colors.warning,
    ToolRisk.destructive => colors.danger,
    _ => colors.neutral,
  };
}

String approvalStateLabel(String state) {
  switch (state) {
    case ApprovalState.notRequired:
      return 'Not required';
    case ApprovalState.pending:
      return 'Pending';
    case ApprovalState.approved:
      return 'Approved';
    case ApprovalState.denied:
      return 'Denied';
    default:
      return state;
  }
}

Color approvalStateColor(AppStatusColors colors, String state) {
  return switch (state) {
    ApprovalState.approved => colors.success,
    ApprovalState.pending => colors.warning,
    ApprovalState.denied => colors.danger,
    _ => colors.neutral,
  };
}

Color eventStatusColor(AppStatusColors colors, String status) {
  return switch (status) {
    AgentEventStatus.success => colors.success,
    AgentEventStatus.running => colors.info,
    AgentEventStatus.failed => colors.danger,
    _ => colors.neutral,
  };
}

/// Short, user-facing activity label for an agent tool.
///
/// Existing filesystem and Notes labels are preserved. Every other registered
/// tool has an explicit purpose-level label. Unknown future tool names are
/// safely humanized from their identifier instead of exposing raw characters.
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
    'create_todo' => 'creating a to-do',
    'complete_todo' => 'completing a to-do',
    'read_todo' => 'reading a to-do',
    'update_todo' => 'updating a to-do',
    'delete_todo' => 'deleting a to-do',
    'list_todos' => 'listing to-dos',
    'create_todo_list' => 'creating a to-do list',
    'rename_todo_list' => 'renaming a to-do list',
    'delete_todo_list' => 'deleting a to-do list',
    'create_event' => 'creating an event',
    'read_event' => 'reading an event',
    'update_event' => 'updating an event',
    'delete_event' => 'deleting an event',
    'create_reminder' => 'creating a reminder',
    'read_reminder' => 'reading a reminder',
    'update_reminder' => 'updating a reminder',
    'delete_reminder' => 'deleting a reminder',
    'list_upcoming' => 'checking upcoming items',
    'create_budget' => 'creating a budget',
    'list_budgets' => 'listing budgets',
    'update_budget' => 'updating a budget',
    'delete_budget' => 'deleting a budget',
    'list_bills' => 'listing bills',
    'create_bill' => 'creating a bill',
    'update_bill' => 'updating a bill',
    'pay_bill' => 'recording a bill payment',
    'delete_bill' => 'deleting a bill',
    'list_goals' => 'listing savings goals',
    'create_goal' => 'creating a savings goal',
    'update_goal' => 'updating a savings goal',
    'add_to_goal' => 'updating what is saved',
    'delete_goal' => 'deleting a savings goal',
    'create_category' => 'creating a category',
    'list_finance_categories' => 'listing categories',
    'update_category' => 'updating a category',
    'delete_category' => 'deleting a category',
    'create_transaction' => 'creating a transaction',
    'list_transactions' => 'listing transactions',
    'update_transaction' => 'updating a transaction',
    'delete_transaction' => 'deleting a transaction',
    'summarize_spending' => 'summarizing spending',
    'save_memory' => 'saving a memory',
    'list_memories' => 'listing memories',
    'read_memory' => 'reading a memory',
    'correct_memory' => 'correcting a memory',
    'delete_memory' => 'deleting a memory',
    'search_web' || 'web_search' => 'searching the web',
    'read_webpage' => 'reading a web page',
    'open_app_destination' => 'opening a page',
    _ => _humanizeToolName(toolName),
  };
}

/// What to call one step: the assistant's own [activity], or a plain phrase
/// such as "Creating a note" when it gave none or wrote a function name.
///
/// Null when there is nothing to show, as for a function that is not a tool.
String? stepLabel(String function, String? activity) {
  if (activity != null &&
      activity.isNotEmpty &&
      !_functionName.hasMatch(activity)) {
    return activity;
  }
  return function == ActionDirectory.inspectDomain
      ? null
      : _gerund(toolActivityLabel(function));
}

final _functionName = RegExp(
  '[A-Za-z]_[A-Za-z]|${ActionDirectory.inspectDomain}',
);

/// Short, user-facing description of a persisted or live agent event.
///
/// Known event types render purpose-level microcopy and ignore the stored
/// description, so raw diagnostics can never leak into progress text. Unknown
/// future event types fall back to a cleaned single-line description.
String agentEventLabel(
  String eventType, {
  required String status,
  String? toolName,
  String? description,
}) {
  final hasTool = toolName != null && toolName.isNotEmpty;
  final gerund = hasTool
      ? _gerund(toolActivityLabel(toolName))
      : 'Using a tool';
  final lowerGerund = gerund.toLowerCase();

  return switch (eventType) {
    AgentEventType.taskStarted => 'Working on your request',
    AgentEventType.intentRecorded => 'Choosing what to do',
    AgentEventType.toolStarted => '$gerund…',
    AgentEventType.toolFinished => switch (status) {
      AgentEventStatus.failed => 'Could not finish $lowerGerund',
      AgentEventStatus.cancelled => 'Stopped $lowerGerund',
      _ => 'Finished $lowerGerund',
    },
    AgentEventType.permissionRequested => 'Waiting for your permission',
    AgentEventType.permissionResolved => switch (status) {
      AgentEventStatus.failed => 'Permission denied',
      AgentEventStatus.cancelled => 'Permission request cancelled',
      _ => 'Permission decision recorded',
    },
    AgentEventType.taskCompleted => 'Task finished',
    AgentEventType.taskFailed => 'Task failed',
    AgentEventType.taskCancelled => 'Task cancelled',
    AgentEventType.taskInterrupted => 'Task interrupted',
    AgentEventType.taskRetryInitiated => 'Retrying the task',
    _ => _cleanedEventDescription(description),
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

String _cleanedEventDescription(String? description) {
  final cleaned = (description ?? '')
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return 'Activity updated';
  if (cleaned.length <= 200) return cleaned;
  return '${cleaned.substring(0, 199)}…';
}
