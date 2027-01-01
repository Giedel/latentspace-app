import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/cancellation/cancellation_cleanup_result.dart';
import '../../../core/cancellation/cancellation_report_reason.dart';
import '../../../core/reversal/reversal_service.dart';
import '../../../shared/agent_status_display.dart';

/// Visual weight of a cancellation report.
enum CancellationReportTone { info, warning, problem }

/// Safe, user-facing summary of what happened to a cancelled run.
///
/// It is built only from the verified [AgentRunResult] and already-sanitized
/// reasons. It never claims an action was undone unless the reversal summary
/// counted it as reversed, and it makes no cleanup claim when the result is
/// unknown.
class CancellationReport {
  const CancellationReport({
    required this.tone,
    required this.headline,
    required this.lines,
    required this.messageText,
  });

  static const String headlineText = 'Task cancelled';

  final CancellationReportTone tone;

  /// Short title, for example `Task cancelled`.
  final String headline;

  /// Full card content, including per-action reasons.
  final List<String> lines;

  /// Short assistant-message content. It never includes per-action reasons.
  final String messageText;

  /// Builds the report for [result], or null when the run was not cancelled.
  static CancellationReport? fromRunResult(
    AgentRunResult result, {
    List<CancellationReportReason> reasons = const [],
  }) {
    if (result.status != AgentTaskStatus.cancelled) return null;
    if (result.taskId.trim().isEmpty) {
      return _build(
        tone: CancellationReportTone.info,
        statusLines: const ['The agent task did not start.'],
      );
    }

    final cleanup = result.cancellationCleanup;
    if (cleanup == null) {
      // An exception may have happened before, during, or after cleanup work.
      // Nothing about records, reversal, or success can be claimed here.
      return _build(
        tone: CancellationReportTone.problem,
        statusLines: const [
          'The cleanup result could not be confirmed.',
          'Please check the task history.',
        ],
      );
    }

    final reasonLines = _reasonLines(reasons);
    switch (cleanup.status) {
      case CancellationCleanupStatus.cleaned:
        final counts = _countLines(cleanup.reversal);
        return _build(
          tone: cleanup.reversal.skipped > 0
              ? CancellationReportTone.warning
              : CancellationReportTone.info,
          statusLines: counts.isEmpty
              ? const ['No changes were left to undo.']
              : const [],
          summary: cleanup.reversal,
          reasonLines: reasonLines,
        );
      case CancellationCleanupStatus.alreadyCleaned:
        return _build(
          tone: CancellationReportTone.info,
          statusLines: const ['The task was already removed.'],
          summary: cleanup.reversal,
          // Old reports for a removed task are not current problems.
        );
      case CancellationCleanupStatus.notCancelled:
        return _build(
          tone: CancellationReportTone.warning,
          statusLines: const [
            'No task records were removed because the task was no longer '
                'marked as cancelled.',
          ],
          summary: cleanup.reversal,
          reasonLines: reasonLines,
        );
      case CancellationCleanupStatus.ownershipRejected:
        return _build(
          tone: CancellationReportTone.warning,
          statusLines: const [
            "The task's records were kept because they could not be safely "
                'matched to it.',
          ],
          summary: cleanup.reversal,
          reasonLines: reasonLines,
        );
      case CancellationCleanupStatus.snapshotCleanupFailed:
        return _build(
          tone: CancellationReportTone.warning,
          statusLines: const [
            'Saved file backups could not be fully removed, so the task was '
                'kept.',
          ],
          summary: cleanup.reversal,
          reasonLines: reasonLines,
        );
      case CancellationCleanupStatus.databaseCleanupFailed:
        return _build(
          tone: CancellationReportTone.problem,
          statusLines: const ["The task's records could not be removed."],
          summary: cleanup.reversal,
          reasonLines: reasonLines,
        );
      case CancellationCleanupStatus.preservedForRecovery
          when cleanup.keptChanges.isNotEmpty ||
              cleanup.unclearChanges.isNotEmpty:
        return _build(
          tone: CancellationReportTone.warning,
          statusLines: [
            if (cleanup.keptChanges.isNotEmpty)
              'Finished before you stopped, and not undone: '
                  '${_named(cleanup.keptChanges)}.',
            if (cleanup.unclearChanges.isNotEmpty)
              'Reported an error, and may have been saved: '
                  '${_named(cleanup.unclearChanges)}.',
          ],
          summary: cleanup.reversal,
          reasonLines: reasonLines,
          retentionLine: 'The task was kept in your history.',
        );
      case CancellationCleanupStatus.preservedForRecovery:
        final detailLine = _detailLine(
          cleanup.detail,
          hasReasons: reasons.isNotEmpty,
        );
        return _build(
          tone: CancellationReportTone.warning,
          summary: cleanup.reversal,
          reasonLines: [?detailLine, ...reasonLines],
          retentionLine: 'The task was kept for recovery.',
        );
    }
  }

  static CancellationReport _build({
    required CancellationReportTone tone,
    List<String> statusLines = const [],
    ReversalSummary? summary,
    List<String> reasonLines = const [],
    String? retentionLine,
  }) {
    final counts = summary == null ? const <String>[] : _countLines(summary);
    final messageParts = <String>[...statusLines, ...counts, ?retentionLine];
    return CancellationReport(
      tone: tone,
      headline: headlineText,
      lines: List<String>.unmodifiable([
        ...statusLines,
        ...counts,
        ...reasonLines,
        ?retentionLine,
      ]),
      messageText: messageParts.isEmpty
          ? headlineText
          : '$headlineText. ${messageParts.join(' ')}',
    );
  }

  /// The changes as the user knows them, each once.
  static String _named(List<String> toolNames) {
    final counts = <String, int>{};
    for (final name in toolNames) {
      final label = toolActivityLabel(name);
      counts[label] = (counts[label] ?? 0) + 1;
    }
    return [
      for (final MapEntry(:key, :value) in counts.entries)
        value == 1 ? key : '$key ($value times)',
    ].join(', ');
  }

  static List<String> _countLines(ReversalSummary summary) {
    return [
      if (summary.reversed > 0) _undoneLine(summary.reversed),
      if (summary.skipped > 0) _skippedLine(summary.skipped),
      if (summary.failed > 0) _failedLine(summary.failed),
      if (summary.unresolved > 0) _unresolvedLine(summary.unresolved),
    ];
  }

  static String _undoneLine(int count) =>
      count == 1 ? '1 action was undone.' : '$count actions were undone.';

  static String _skippedLine(int count) => count == 1
      ? '1 action was left as it was.'
      : '$count actions were left as they were.';

  static String _failedLine(int count) => count == 1
      ? '1 action could not be undone.'
      : '$count actions could not be undone.';

  static String _unresolvedLine(int count) => count == 1
      ? '1 action still needs attention.'
      : '$count actions still need attention.';

  static String? _detailLine(String? detail, {required bool hasReasons}) {
    return switch (detail) {
      'reversal_failed' => 'Undoing changes did not finish.',
      'blocking_journal_entries' => 'Some actions still need attention.',
      'journal_entries_remaining' => 'Some recorded actions still need review.',
      'journal_metadata_invalid' =>
        'Cleanup could not verify the saved action details.',
      // The per-action reason already explains a skipped action.
      'reversal_skipped' when hasReasons => null,
      'reversal_skipped' => 'An action was left as it was.',
      'legacy_snapshots' => 'Cleanup could not verify the saved file backups.',
      'snapshots_appeared_during_cleanup' =>
        'New saved file backups appeared during cleanup.',
      _ => 'Cleanup could not be verified.',
    };
  }

  static List<String> _reasonLines(List<CancellationReportReason> reasons) {
    final seen = <String>{};
    return [
      for (final reason in reasons)
        if (reason.message.trim().isNotEmpty && seen.add(reason.message))
          reason.message,
    ];
  }
}
