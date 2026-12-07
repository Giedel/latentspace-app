import '../agent_status.dart';

class PermissionDecision {
  const PermissionDecision({required this.state, required this.reason});

  /// One of the values in `ApprovalState`.
  final String state;
  final String reason;

  bool get allowed =>
      state == ApprovalState.notRequired || state == ApprovalState.approved;
}

/// Risk-based and task-scope approval policy.
///
/// Safe tools run without prompting. In autonomous mode, tools within the
/// approved task scope whose risk is in [scopedAutoApproveRiskLevels] (by
/// default `safe` and `destructive`) also run without prompting. Per-task cached
/// approvals in [taskApprovedTools] allow repeated destructive calls without
/// re-prompting. `sensitive` and `external` tools always require explicit
/// per-call user approval regardless of policy sets. A missing or `denied`
/// state blocks execution.
class ToolPermissionPolicy {
  const ToolPermissionPolicy({
    this.autoApproveRiskLevels = const {ToolRisk.safe},
    this.scopedAutoApproveTools = const {},
    this.scopedAutoApproveRiskLevels = const {
      ToolRisk.safe,
      ToolRisk.destructive,
    },
    this.taskApprovedTools = const {},
  });

  final Set<String> autoApproveRiskLevels;
  final Set<String> scopedAutoApproveTools;
  final Set<String> scopedAutoApproveRiskLevels;
  final Set<String> taskApprovedTools;

  PermissionDecision evaluate({
    required String risk,
    String? toolName,
    String requestedState = ApprovalState.notRequired,
  }) {
    if (!ToolRisk.all.contains(risk)) {
      throw ArgumentError.value(risk, 'risk', 'Unknown tool risk');
    }
    if (requestedState == ApprovalState.denied) {
      return const PermissionDecision(
        state: ApprovalState.denied,
        reason: 'User denied the operation',
      );
    }
    if (risk == ToolRisk.sensitive || risk == ToolRisk.external) {
      if (requestedState == ApprovalState.approved) {
        return const PermissionDecision(
          state: ApprovalState.approved,
          reason: 'User approved the operation',
        );
      }
      return PermissionDecision(
        state: ApprovalState.pending,
        reason: 'Explicit per-call approval required for $risk tools',
      );
    }
    if (autoApproveRiskLevels.contains(risk)) {
      return const PermissionDecision(
        state: ApprovalState.notRequired,
        reason: 'Risk level is auto-approved',
      );
    }
    if (toolName != null && taskApprovedTools.contains(toolName)) {
      return const PermissionDecision(
        state: ApprovalState.approved,
        reason: 'Tool approved for this task',
      );
    }
    if (toolName != null &&
        scopedAutoApproveTools.contains(toolName) &&
        scopedAutoApproveRiskLevels.contains(risk)) {
      return const PermissionDecision(
        state: ApprovalState.notRequired,
        reason: 'Tool is within approved autonomous task scope',
      );
    }
    if (requestedState == ApprovalState.approved) {
      return const PermissionDecision(
        state: ApprovalState.approved,
        reason: 'User approved the operation',
      );
    }
    return PermissionDecision(
      state: ApprovalState.pending,
      reason: 'Approval required for $risk tools',
    );
  }
}
