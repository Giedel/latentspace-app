import '../agent_status.dart';

class PermissionDecision {
  const PermissionDecision({required this.state, required this.reason});

  /// One of the values in `ApprovalState`.
  final String state;
  final String reason;

  bool get allowed =>
      state == ApprovalState.notRequired || state == ApprovalState.approved;
}

/// Risk-based approval policy.
///
/// Safe tools run without prompting. Riskier tools require an explicit
/// `approved` state supplied by the permission UI / resolver. A missing or
/// `denied` state blocks execution.
class ToolPermissionPolicy {
  const ToolPermissionPolicy({
    this.autoApproveRiskLevels = const {ToolRisk.safe},
  });

  final Set<String> autoApproveRiskLevels;

  PermissionDecision evaluate({
    required String risk,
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
    if (autoApproveRiskLevels.contains(risk)) {
      return const PermissionDecision(
        state: ApprovalState.notRequired,
        reason: 'Risk level is auto-approved',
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
