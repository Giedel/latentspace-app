import 'package:material_ui/material_ui.dart';

import '../core/ai/agent/agent_status.dart';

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

Color taskStatusColor(String status) {
  switch (status) {
    case AgentTaskStatus.completed:
      return Colors.green;
    case AgentTaskStatus.running:
      return Colors.blue;
    case AgentTaskStatus.waitingPermission:
      return Colors.orange;
    case AgentTaskStatus.queued:
      return Colors.blueGrey;
    case AgentTaskStatus.failed:
      return Colors.red;
    case AgentTaskStatus.interrupted:
      return Colors.deepOrange;
    case AgentTaskStatus.cancelled:
      return Colors.grey;
    default:
      return Colors.grey;
  }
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

Color toolRiskColor(String risk) {
  switch (risk) {
    case ToolRisk.safe:
      return Colors.green;
    case ToolRisk.change:
      return Colors.teal;
    case ToolRisk.destructive:
      return Colors.orange;
    case ToolRisk.sensitive:
      return Colors.deepPurple;
    case ToolRisk.external:
      return Colors.indigo;
    default:
      return Colors.grey;
  }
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

Color approvalStateColor(String state) {
  switch (state) {
    case ApprovalState.approved:
      return Colors.green;
    case ApprovalState.pending:
      return Colors.orange;
    case ApprovalState.denied:
      return Colors.red;
    case ApprovalState.notRequired:
      return Colors.blueGrey;
    default:
      return Colors.grey;
  }
}

Color eventStatusColor(String status) {
  switch (status) {
    case AgentEventStatus.success:
      return Colors.green;
    case AgentEventStatus.running:
      return Colors.blue;
    case AgentEventStatus.failed:
      return Colors.red;
    case AgentEventStatus.cancelled:
      return Colors.grey;
    default:
      return Colors.grey;
  }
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

/// Local `YYYY-MM-DD HH:mm:ss` timestamp; avoids adding a date dependency.
String formatDateTime(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}
