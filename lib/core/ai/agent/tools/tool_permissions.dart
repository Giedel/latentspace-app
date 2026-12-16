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
/// re-prompting. Risks in [explicitApprovalRiskLevels] (by default `sensitive`
/// and `external`) always require explicit per-call user approval regardless of
/// the other policy sets; Auto mode configures this set empty. A missing or
/// `denied` state blocks execution.
class ToolPermissionPolicy {
  const ToolPermissionPolicy({
    this.autoApproveRiskLevels = const {ToolRisk.safe},
    this.scopedAutoApproveTools = const {},
    this.scopedAutoApproveRiskLevels = const {
      ToolRisk.safe,
      ToolRisk.destructive,
    },
    this.taskApprovedTools = const {},
    this.blockedRiskLevels = const {},
    this.blockedUnapprovedRiskLevels = const {},
    this.explicitApprovalRiskLevels = const {
      ToolRisk.sensitive,
      ToolRisk.external,
    },
  });

  final Set<String> autoApproveRiskLevels;
  final Set<String> scopedAutoApproveTools;
  final Set<String> scopedAutoApproveRiskLevels;
  final Set<String> taskApprovedTools;

  /// Risks that always require an explicit per-call user approval, regardless
  /// of the auto-approve sets. Defaults to `sensitive` and `external`.
  final Set<String> explicitApprovalRiskLevels;

  /// Risks that can never run under the current permission mode without a
  /// future approved policy change (for example, prompts are disabled).
  final Set<String> blockedRiskLevels;

  /// Risks that may run only when explicitly present in approved task scope.
  final Set<String> blockedUnapprovedRiskLevels;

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
    if (blockedRiskLevels.contains(risk)) {
      return PermissionDecision(
        state: ApprovalState.denied,
        reason: '$risk tools require a user decision that this mode blocks',
      );
    }
    if (explicitApprovalRiskLevels.contains(risk)) {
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
        reason: 'Tool is within approved task scope',
      );
    }
    if (blockedUnapprovedRiskLevels.contains(risk)) {
      return PermissionDecision(
        state: ApprovalState.denied,
        reason:
            '$risk tools require explicit task scope or a user decision '
            'that this mode blocks',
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
