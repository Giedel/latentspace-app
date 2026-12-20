import '../database/app_database.dart' show ReversalFailureReport;
import '../database/daos/reversal_failure_report_dao.dart';
import 'cancellation_report_reason.dart';

/// Reads durable reversal reports for one task without exposing database rows.
abstract interface class CancellationReportReader {
  /// Returns safe reasons for [taskId], newest first, or an empty list.
  Future<List<CancellationReportReason>> readForTask(String taskId);
}

/// [CancellationReportReader] backed by [ReversalFailureReportDao].
///
/// It is deliberately strict: resolved reports are dropped, messages must be
/// one of the fixed sentences current reverse handlers can produce, and
/// everything else becomes one generic fallback. It never throws.
class DurableCancellationReportReader implements CancellationReportReader {
  DurableCancellationReportReader(this._reports);

  /// Maximum number of reasons returned for one task.
  static const int maxReasons = 5;

  /// Maximum length of a displayed reason message.
  static const int maxMessageLength = 120;

  /// Safe replacement for messages that are not on the allowlist.
  static const String fallbackMessage =
      'An action could not be reversed safely.';

  /// Every sentence a current handler or the reversal service can persist.
  ///
  /// This list must be extended when a handler adds a new user-safe message.
  /// Unknown text is never shown, even if it is short and well formatted.
  static const Set<String> approvedMessages = {
    // Notes reversal handler.
    'The note action was already undone.',
    'The note changed after the task, so it was kept.',
    'The note no longer exists and could not be restored.',
    'The recorded note state was invalid.',
    'The note action could not be reversed safely.',
    // Filesystem reversal handler.
    'A file changed after the task, so it was kept.',
    'A saved file backup is missing, so nothing was changed there.',
    'A saved file backup was damaged, so nothing was changed there.',
    'Some file changes could not be undone.',
    'The recorded filesystem state was invalid.',
    'The saved file backup did not match the recorded action.',
    'The saved file backup could not be read.',
    // Journal reversal service.
    'No reversal handler could undo this action.',
    'The reversal handler did not complete safely.',
    'A previous reversal attempt left this action unresolved.',
    // ReversalResult fallback.
    'The action could not be reversed safely.',
  };

  final ReversalFailureReportDao _reports;

  /// Whether [message] is an approved, content-free handler message.
  static bool isApprovedMessage(String message) {
    return approvedMessages.contains(_normalize(message));
  }

  @override
  Future<List<CancellationReportReason>> readForTask(String taskId) async {
    final trimmed = taskId.trim();
    if (trimmed.isEmpty) return const [];

    final List<ReversalFailureReport> rows;
    try {
      rows = await _reports.getForTask(trimmed);
    } catch (_) {
      return const [];
    }

    final seen = <String>{};
    final reasons = <CancellationReportReason>[];
    for (final row in rows) {
      // A resolved report is history, not a current problem.
      if (row.resolvedAt != null) continue;
      final raw = _normalize(row.safeMessage);
      final message = isApprovedMessage(raw) ? _cap(raw) : fallbackMessage;
      if (!seen.add(message)) continue;
      reasons.add(
        CancellationReportReason(
          outcome: _outcome(row.outcome),
          message: message,
        ),
      );
      if (reasons.length >= maxReasons) break;
    }
    return List<CancellationReportReason>.unmodifiable(reasons);
  }

  static CancellationReportReasonOutcome _outcome(String outcome) {
    return switch (outcome) {
      'failed' => CancellationReportReasonOutcome.failed,
      'skipped' => CancellationReportReasonOutcome.skipped,
      _ => CancellationReportReasonOutcome.other,
    };
  }

  /// Replaces control characters and collapses whitespace.
  static String _normalize(String value) {
    return value
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _cap(String value) {
    if (value.length <= maxMessageLength) return value;
    return '${value.substring(0, maxMessageLength - 3)}...';
  }
}
