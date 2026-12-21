import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/reversal/recovery_assessment.dart';

void main() {
  TaskRecoveryAssessment assessment({
    String taskId = 'task-1',
    String? taskStatus = AgentTaskStatus.cancelled,
    Map<String, int> counts = const {},
    List<String> messages = const [],
    int unrestoredSnapshots = 0,
    int restoredSnapshots = 0,
    int missingSnapshots = 0,
    int unknownSnapshots = 0,
  }) {
    return TaskRecoveryAssessment(
      taskId: taskId,
      taskStatus: taskStatus,
      entryCounts: counts,
      safeMessages: messages,
      unrestoredSnapshotRows: unrestoredSnapshots,
      restoredSnapshotRows: restoredSnapshots,
      missingSnapshotFiles: missingSnapshots,
      unknownSnapshotFiles: unknownSnapshots,
    );
  }

  test('empty counts have no recovery data and need no attention', () {
    final empty = assessment();

    expect(empty.totalEntries, 0);
    expect(empty.state, RecoveryState.complete);
    expect(empty.hasRecoveryData, isFalse);
    expect(empty.needsAttention, isFalse);
  });

  test('counts are read per journal status with a zero default', () {
    final withEntries = assessment(
      counts: const {
        JournalEntryStatus.pending: 2,
        JournalEntryStatus.reversing: 1,
        JournalEntryStatus.failed: 1,
        JournalEntryStatus.skipped: 3,
      },
    );

    expect(withEntries.pendingCount, 2);
    expect(withEntries.reversingCount, 1);
    expect(withEntries.failedCount, 1);
    expect(withEntries.skippedCount, 3);
    expect(withEntries.count('unknown'), 0);
    expect(withEntries.totalEntries, 7);
  });

  test('state priority is blocked, interrupted, pending, complete', () {
    expect(
      assessment(
        counts: const {
          JournalEntryStatus.pending: 1,
          JournalEntryStatus.reversing: 1,
          JournalEntryStatus.failed: 1,
        },
      ).state,
      RecoveryState.blocked,
    );
    expect(
      assessment(
        counts: const {
          JournalEntryStatus.pending: 1,
          JournalEntryStatus.reversing: 1,
        },
      ).state,
      RecoveryState.interrupted,
    );
    expect(
      assessment(counts: const {JournalEntryStatus.pending: 1}).state,
      RecoveryState.pending,
    );
    expect(
      assessment(counts: const {JournalEntryStatus.skipped: 1}).state,
      RecoveryState.complete,
    );
  });

  test('skipped entries alone do not produce a pending state', () {
    final skipped = assessment(counts: const {JournalEntryStatus.skipped: 1});

    expect(skipped.state, RecoveryState.complete);
    expect(skipped.hasRecoveryData, isTrue);
    expect(skipped.needsAttention, isFalse);
  });

  test('reports alone do not produce a pending state', () {
    final reported = assessment(
      messages: const ['The note changed after the task, so it was kept.'],
    );

    expect(reported.state, RecoveryState.complete);
    expect(reported.hasRecoveryData, isTrue);
    expect(reported.needsAttention, isFalse);
  });

  test('missing or unknown snapshots raise attention separately', () {
    final missing = assessment(unrestoredSnapshots: 1, missingSnapshots: 1);
    final unknown = assessment(unrestoredSnapshots: 1, unknownSnapshots: 1);

    expect(missing.state, RecoveryState.complete);
    expect(missing.hasSnapshotAttention, isTrue);
    expect(missing.needsAttention, isTrue);
    expect(unknown.hasSnapshotAttention, isTrue);
    expect(unknown.needsAttention, isTrue);
  });

  test('separates unrestored backups from restored ones', () {
    final onlyRequired = assessment(unrestoredSnapshots: 2);
    final onlyRestored = assessment(restoredSnapshots: 2);
    final both = assessment(unrestoredSnapshots: 1, restoredSnapshots: 3);

    expect(onlyRequired.unrestoredSnapshotRows, 2);
    expect(onlyRequired.restoredSnapshotRows, 0);
    expect(onlyRequired.hasSnapshotAttention, isFalse);
    expect(onlyRestored.unrestoredSnapshotRows, 0);
    expect(onlyRestored.restoredSnapshotRows, 2);
    expect(onlyRestored.snapshotRows, 2);
    expect(onlyRestored.hasSnapshotAttention, isFalse);
    expect(both.snapshotRows, 4);
  });

  test('protects its collections from later input changes', () {
    final counts = <String, int>{JournalEntryStatus.pending: 1};
    final messages = <String>[
      'The note changed after the task, so it was kept.',
    ];
    final guarded = assessment(counts: counts, messages: messages);

    counts[JournalEntryStatus.pending] = 9;
    messages.add('Another message');

    expect(guarded.pendingCount, 1);
    expect(guarded.safeMessages, hasLength(1));
    expect(
      () => guarded.entryCounts[JournalEntryStatus.pending] = 5,
      throwsUnsupportedError,
    );
    expect(
      () => guarded.safeMessages.add('Another message'),
      throwsUnsupportedError,
    );
  });

  test('has recovery data when any source contains data', () {
    expect(
      assessment(counts: const {JournalEntryStatus.pending: 1}).hasRecoveryData,
      isTrue,
    );
    expect(assessment(unrestoredSnapshots: 1).hasRecoveryData, isTrue);
    expect(assessment(messages: const ['kept']).hasRecoveryData, isTrue);
    expect(
      assessment(taskStatus: AgentTaskStatus.running).hasRecoveryData,
      isFalse,
    );
  });
}
