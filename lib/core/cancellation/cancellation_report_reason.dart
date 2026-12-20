/// Category of one durable reversal report, reduced to what the UI may say.
enum CancellationReportReasonOutcome { failed, skipped, other }

/// One safe explanation for an action that was not reversed.
///
/// It carries no database row, id, domain, action, target, or reason code -
/// only a bounded outcome and an approved user-safe sentence. It deliberately
/// has no database dependency so presentation models can stay Drift-free.
class CancellationReportReason {
  const CancellationReportReason({
    required this.outcome,
    required this.message,
  });

  final CancellationReportReasonOutcome outcome;
  final String message;

  @override
  String toString() => 'CancellationReportReason(${outcome.name}, $message)';
}
