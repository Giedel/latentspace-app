import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reason.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';
import 'package:latentspace/features/agent/models/cancellation_report.dart';

void main() {
  AgentRunResult cancelled({
    String taskId = 'task-1',
    CancellationCleanupResult? cleanup,
  }) {
    return AgentRunResult(
      taskId: taskId,
      status: AgentTaskStatus.cancelled,
      cancellationCleanup: cleanup,
    );
  }

  CancellationCleanupResult cleanup({
    required CancellationCleanupStatus status,
    ReversalSummary reversal = const ReversalSummary(),
    String? detail,
  }) {
    return CancellationCleanupResult(
      taskId: 'task-1',
      status: status,
      reversal: reversal,
      detail: detail,
    );
  }

  group('non-cancelled runs', () {
    test('completed and failed runs produce no cancellation report', () {
      expect(
        CancellationReport.fromRunResult(
          const AgentRunResult(
            taskId: 'task-1',
            status: AgentTaskStatus.completed,
          ),
        ),
        isNull,
      );
      expect(
        CancellationReport.fromRunResult(
          const AgentRunResult(
            taskId: 'task-1',
            status: AgentTaskStatus.failed,
            errorDetails: 'boom',
          ),
        ),
        isNull,
      );
    });
  });

  group('run state', () {
    test('a cancellation before the task started says nothing started', () {
      final report = CancellationReport.fromRunResult(cancelled(taskId: ''))!;

      expect(report.headline, 'Task cancelled');
      expect(report.lines, ['The agent task did not start.']);
      expect(
        report.messageText,
        'Task cancelled. The agent task did not start.',
      );
      expect(report.tone, CancellationReportTone.info);
    });

    test('an unconfirmed cleanup result makes no cleanup claim', () {
      final report = CancellationReport.fromRunResult(cancelled())!;

      expect(report.lines, [
        'The cleanup result could not be confirmed.',
        'Please check the task history.',
      ]);
      expect(report.tone, CancellationReportTone.problem);
      for (final forbidden in ['kept', 'removed', 'undone', 'succeeded']) {
        expect(report.messageText.toLowerCase(), isNot(contains(forbidden)));
      }
    });

    test('an already cleaned task is reported without a reversal claim', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(status: CancellationCleanupStatus.alreadyCleaned),
        ),
      )!;

      expect(report.lines, ['The task was already removed.']);
      expect(report.messageText, contains('already removed'));
      expect(report.messageText, isNot(contains('undone')));
      expect(report.tone, CancellationReportTone.info);
    });

    test('an already cleaned task does not show old failure reasons', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(status: CancellationCleanupStatus.alreadyCleaned),
        ),
        reasons: const [
          CancellationReportReason(
            outcome: CancellationReportReasonOutcome.failed,
            message: 'Some file changes could not be undone.',
          ),
        ],
      )!;

      expect(
        report.lines,
        isNot(contains('Some file changes could not be undone.')),
      );
      expect(report.lines, ['The task was already removed.']);
    });

    test('a task that was no longer cancelled claims no removal', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(status: CancellationCleanupStatus.notCancelled),
        ),
      )!;

      expect(report.lines, [
        'No task records were removed because the task was no longer '
            'marked as cancelled.',
      ]);
      expect(report.tone, CancellationReportTone.warning);
    });
  });

  group('cleaned interaction', () {
    test('verified reversals are reported as undone', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.cleaned,
            reversal: const ReversalSummary(reversed: 2),
          ),
        ),
      )!;

      expect(report.lines, ['2 actions were undone.']);
      expect(report.messageText, 'Task cancelled. 2 actions were undone.');
      expect(report.tone, CancellationReportTone.info);
    });

    test('one reversal uses singular wording', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.cleaned,
            reversal: const ReversalSummary(reversed: 1),
          ),
        ),
      )!;

      expect(report.lines, ['1 action was undone.']);
    });

    test('an empty summary claims only that nothing was left to undo', () {
      final report = CancellationReport.fromRunResult(
        cancelled(cleanup: cleanup(status: CancellationCleanupStatus.cleaned)),
      )!;

      expect(report.lines, ['No changes were left to undo.']);
      expect(report.messageText, isNot(contains('no changes were made')));
    });

    test('a skipped action is never called undone', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.cleaned,
            reversal: const ReversalSummary(skipped: 1),
          ),
        ),
        reasons: const [
          CancellationReportReason(
            outcome: CancellationReportReasonOutcome.skipped,
            message: 'The note changed after the task, so it was kept.',
          ),
        ],
      )!;

      expect(report.lines, contains('1 action was left as it was.'));
      expect(
        report.lines,
        contains('The note changed after the task, so it was kept.'),
      );
      expect(report.lines.join(' '), isNot(contains('undone')));
      expect(report.tone, CancellationReportTone.warning);
    });

    test('per-action reasons stay out of the assistant message', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.cleaned,
            reversal: const ReversalSummary(skipped: 1),
          ),
        ),
        reasons: const [
          CancellationReportReason(
            outcome: CancellationReportReasonOutcome.skipped,
            message: 'The note changed after the task, so it was kept.',
          ),
        ],
      )!;

      expect(report.messageText, isNot(contains('changed after the task')));
      expect(report.messageText, contains('1 action was left as it was.'));
    });
  });

  group('preserved interaction', () {
    test('blocking entries say the task was kept', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.preservedForRecovery,
            detail: 'blocking_journal_entries',
          ),
        ),
      )!;

      expect(report.lines, [
        'Some actions still need attention.',
        'The task was kept for recovery.',
      ]);
      expect(report.messageText, contains('kept for recovery'));
      expect(report.tone, CancellationReportTone.warning);
    });

    test('a reversal exception says undoing did not finish', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.preservedForRecovery,
            detail: 'reversal_failed',
          ),
        ),
      )!;

      expect(report.lines, contains('Undoing changes did not finish.'));
    });

    test('counts and reasons are reported together', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.preservedForRecovery,
            reversal: const ReversalSummary(
              reversed: 1,
              skipped: 1,
              failed: 1,
              unresolved: 1,
            ),
            detail: 'blocking_journal_entries',
          ),
        ),
      )!;

      expect(report.lines, [
        '1 action was undone.',
        '1 action was left as it was.',
        '1 action could not be undone.',
        '1 action still needs attention.',
        'Some actions still need attention.',
        'The task was kept for recovery.',
      ]);
    });

    test('an unknown detail never leaks the raw code', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.preservedForRecovery,
            detail: 'internal_code_xyz',
          ),
        ),
      )!;

      expect(report.lines, contains('Cleanup could not be verified.'));
      expect(report.lines.join(' '), isNot(contains('internal_code_xyz')));
    });
  });

  group('cleanup failures', () {
    test('ownership rejection claims only that records were kept', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(status: CancellationCleanupStatus.ownershipRejected),
        ),
      )!;

      expect(report.lines, [
        "The task's records were kept because they could not be safely "
            'matched to it.',
      ]);
      expect(report.tone, CancellationReportTone.warning);
    });

    test('snapshot failure says backups could not be fully removed', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.snapshotCleanupFailed,
          ),
        ),
      )!;

      expect(report.lines, [
        'Saved file backups could not be fully removed, so the task was kept.',
      ]);
    });

    test('a database cleanup failure makes no kept or undone claim', () {
      final report = CancellationReport.fromRunResult(
        cancelled(
          cleanup: cleanup(
            status: CancellationCleanupStatus.databaseCleanupFailed,
          ),
        ),
      )!;

      expect(report.lines, ["The task's records could not be removed."]);
      expect(report.tone, CancellationReportTone.problem);
      expect(report.messageText, isNot(contains('kept')));
      expect(report.messageText, isNot(contains('undone')));
    });
  });

  group('claim invariants', () {
    test('no summary ever claims an action was undone', () {
      const cleanups = [
        CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.preservedForRecovery,
          reversal: ReversalSummary(skipped: 1, failed: 1),
        ),
        CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.cleaned,
          reversal: ReversalSummary(skipped: 1),
        ),
        CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.alreadyCleaned,
        ),
      ];

      for (final cleanup in cleanups) {
        final report = CancellationReport.fromRunResult(
          cancelled(cleanup: cleanup),
        )!;
        expect(
          report.messageText,
          isNot(matches(RegExp(r'\bactions? (was|were) undone'))),
        );
      }
    });

    for (final status in CancellationCleanupStatus.values) {
      test('${status.name} report never says all changes were undone', () {
        final report = CancellationReport.fromRunResult(
          cancelled(cleanup: cleanup(status: status)),
        )!;

        expect(
          report.messageText.toLowerCase(),
          isNot(contains('all changes')),
        );
      });
    }
  });

  test('changes that stay are named once each, with the kept task', () {
    final report = CancellationReport.fromRunResult(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
        cancellationCleanup: CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.preservedForRecovery,
          reversal: ReversalSummary(reversed: 1),
          keptChanges: [
            'create_transaction',
            'create_reminder',
            'create_transaction',
          ],
          detail: 'changes_not_undone',
        ),
      ),
    )!;

    expect(report.tone, CancellationReportTone.warning);
    expect(report.lines, [
      'Finished before you stopped, and not undone: '
          'creating a transaction (2 times), creating a reminder.',
      '1 action was undone.',
      'The task was kept in your history.',
    ]);
    expect(report.messageText, isNot(contains('No changes were left')));
  });

  test('a change that may have been saved is named as unsure', () {
    final report = CancellationReport.fromRunResult(
      const AgentRunResult(
        taskId: 'task-1',
        status: AgentTaskStatus.cancelled,
        cancellationCleanup: CancellationCleanupResult(
          taskId: 'task-1',
          status: CancellationCleanupStatus.preservedForRecovery,
          unclearChanges: ['create_transaction'],
          detail: 'changes_not_undone',
        ),
      ),
    )!;

    expect(
      report.lines.first,
      'Reported an error, and may have been saved: creating a transaction.',
    );
  });
}
