import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/ai/agent/agent_status.dart';
import '../core/database/app_database.dart';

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

String toolCallOutcomeLabel(AgentToolCall call) {
  if (call.approvalState == ApprovalState.denied) {
    return 'Permission denied';
  }
  if (call.completedAt == null) {
    return 'Outcome uncertain';
  }
  if (call.resultJson == null || call.resultJson!.trim().isEmpty) {
    return call.errorDetails == null
        ? 'Outcome uncertain'
        : 'Could not complete';
  }

  try {
    final decoded = jsonDecode(call.resultJson!);
    if (decoded is! Map<String, Object?>) {
      return 'Outcome uncertain';
    }
    if (decoded['status'] == 'error' ||
        decoded.containsKey('error_code') ||
        decoded.containsKey('error')) {
      return 'Could not complete';
    }
    return 'Completed successfully';
  } on FormatException {
    return 'Outcome uncertain';
  }
}

Color toolCallOutcomeColor(AgentToolCall call, ColorScheme colors) {
  if (call.approvalState == ApprovalState.denied ||
      call.errorDetails != null ||
      call.resultJson?.contains('"status":"error"') == true ||
      call.resultJson?.contains('"error_code"') == true ||
      call.resultJson?.contains('"error"') == true) {
    return colors.error;
  }
  if (call.completedAt == null ||
      call.resultJson == null ||
      call.resultJson!.trim().isEmpty) {
    return colors.onSurfaceVariant;
  }
  return Colors.green;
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

/// Local `YYYY-MM-DD HH:mm:ss` timestamp; avoids adding a date dependency.
String formatDateTime(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}
