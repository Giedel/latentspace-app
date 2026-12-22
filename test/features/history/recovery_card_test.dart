import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/reversal/recovery_assessment.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/history/widgets/recovery_card.dart';
import 'package:material_ui/material_ui.dart';

class _FakeRecoveryService implements TaskRecoveryService {
  _FakeRecoveryService({this.result = const ReversalSummary(reversed: 1)});

  ReversalSummary result;
  Object? error;
  int calls = 0;
  String? lastTaskId;

  @override
  Future<ReversalSummary> recoverTaskActions({
    required String taskId,
    String? conversationId,
  }) async {
    calls++;
    lastTaskId = taskId;
    final failure = error;
    if (failure != null) throw failure;
    return result;
  }
}

void main() {
  TaskRecoveryAssessment assessment({
    Map<String, int> counts = const {},
    List<String> messages = const [],
    int unrestoredSnapshots = 0,
    int restoredSnapshots = 0,
    int missingSnapshots = 0,
    int unknownSnapshots = 0,
  }) {
    return TaskRecoveryAssessment(
      taskId: 'task-1',
      taskStatus: AgentTaskStatus.cancelled,
      entryCounts: counts,
      safeMessages: messages,
      unrestoredSnapshotRows: unrestoredSnapshots,
      restoredSnapshotRows: restoredSnapshots,
      missingSnapshotFiles: missingSnapshots,
      unknownSnapshotFiles: unknownSnapshots,
    );
  }

  Widget wrap(
    AsyncValue<TaskRecoveryAssessment?> value, {
    TaskRecoveryService? recovery,
  }) {
    return ProviderScope(
      overrides: [
        if (recovery != null)
          taskRecoveryServiceProvider.overrideWith((ref) async => recovery),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RecoveryCard(taskId: 'task-1', assessment: value),
        ),
      ),
    );
  }

  testWidgets('renders nothing while loading', (tester) async {
    await tester.pumpWidget(wrap(const AsyncLoading()));

    expect(find.textContaining('Recovery'), findsNothing);
  });

  testWidgets('renders a safe error message', (tester) async {
    await tester.pumpWidget(
      wrap(AsyncValue.error(StateError('/secret/path'), StackTrace.empty)),
    );

    expect(find.text('Recovery status could not be loaded.'), findsOneWidget);
    expect(find.textContaining('/secret/path'), findsNothing);
  });

  testWidgets('renders nothing for a missing task', (tester) async {
    await tester.pumpWidget(wrap(const AsyncValue.data(null)));

    expect(find.textContaining('Recovery'), findsNothing);
  });

  testWidgets('renders nothing when there is no recovery data', (tester) async {
    await tester.pumpWidget(wrap(AsyncValue.data(assessment())));

    expect(find.textContaining('Recovery'), findsNothing);
  });

  testWidgets('renders the pending state', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.pending: 1}),
        ),
      ),
    );

    expect(find.text('Recovery is pending'), findsOneWidget);
    expect(find.text('1 action is waiting to be undone.'), findsOneWidget);
    expect(
      find.text('No automatic recovery is available for this task.'),
      findsOneWidget,
    );
  });

  testWidgets('renders the interrupted state', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.reversing: 1}),
        ),
      ),
    );

    expect(find.text('Recovery was interrupted'), findsOneWidget);
    expect(
      find.text('1 action was interrupted while being undone.'),
      findsOneWidget,
    );
  });

  testWidgets('renders the blocked state with a safe message', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(
            counts: const {JournalEntryStatus.failed: 1},
            messages: const [
              'The note changed after the task, so it was kept.',
            ],
          ),
        ),
      ),
    );

    expect(find.text('Recovery is blocked'), findsOneWidget);
    expect(find.text('1 action could not be undone.'), findsOneWidget);
    expect(
      find.text('The note changed after the task, so it was kept.'),
      findsOneWidget,
    );
    expect(find.text('Unresolved records are preserved.'), findsOneWidget);
  });

  testWidgets('renders the complete state for skipped entries', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.skipped: 2}),
        ),
      ),
    );

    expect(find.text('No recovery is pending'), findsOneWidget);
    expect(find.text('2 resolved actions.'), findsOneWidget);
    expect(find.textContaining('waiting to be undone'), findsNothing);
  });

  testWidgets('reports missing snapshots separately', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(unrestoredSnapshots: 1, missingSnapshots: 1),
        ),
      ),
    );

    expect(
      find.text('Saved file backups: 1 required, 1 missing.'),
      findsOneWidget,
    );
    expect(find.textContaining('could not be undone'), findsNothing);
  });

  testWidgets('reports unknown snapshots separately', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(unrestoredSnapshots: 2, unknownSnapshots: 2),
        ),
      ),
    );

    expect(
      find.text('Saved file backups: 2 required, 2 could not be checked.'),
      findsOneWidget,
    );
  });

  testWidgets('restored backups are shown separately from required ones', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(
            unrestoredSnapshots: 1,
            restoredSnapshots: 2,
            missingSnapshots: 1,
          ),
        ),
      ),
    );

    expect(
      find.text('Saved file backups: 1 required, 1 missing.'),
      findsOneWidget,
    );
    expect(
      find.text('2 saved file backups were already restored.'),
      findsOneWidget,
    );
    expect(find.textContaining('available for recovery'), findsNothing);
  });

  testWidgets('restored-only backups never show a required count', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(AsyncValue.data(assessment(restoredSnapshots: 1))),
    );

    expect(
      find.text('1 saved file backup was already restored.'),
      findsOneWidget,
    );
    expect(find.textContaining('required'), findsNothing);
  });

  testWidgets('offers no controls while nothing is preserved', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(
            counts: const {JournalEntryStatus.pending: 1},
            unrestoredSnapshots: 1,
            missingSnapshots: 1,
          ),
        ),
      ),
    );

    expect(find.byType(ButtonStyleButton), findsNothing);
    for (final label in ['Retry', 'Dismiss', 'Clean up', 'Accept', 'Discard']) {
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('shows the retry action for preserved entries', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.failed: 1}),
        ),
        recovery: _FakeRecoveryService(),
      ),
    );

    expect(find.text('Retry recovery'), findsOneWidget);
    expect(find.text('No automatic recovery is available'), findsNothing);
  });

  testWidgets('confirms before retrying and reports verified counters', (
    tester,
  ) async {
    final recovery = _FakeRecoveryService(
      result: const ReversalSummary(reversed: 2, failed: 1),
    );
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.failed: 1}),
        ),
        recovery: recovery,
      ),
    );

    await tester.tap(find.text('Retry recovery'));
    await tester.pumpAndSettle();
    expect(find.text('Retry recovery?'), findsOneWidget);
    expect(recovery.calls, 0);

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Retry recovery'),
      ),
    );
    await tester.pumpAndSettle();

    expect(recovery.calls, 1);
    expect(recovery.lastTaskId, 'task-1');
    expect(
      find.text(
        'Recovery finished: 2 actions were undone. '
        '1 action could not be undone.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('keeps everything when the person declines recovery', (
    tester,
  ) async {
    final recovery = _FakeRecoveryService();
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.reversing: 1}),
        ),
        recovery: recovery,
      ),
    );

    await tester.tap(find.text('Retry recovery'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep as is'));
    await tester.pumpAndSettle();

    expect(recovery.calls, 0);
    expect(find.textContaining('Recovery finished'), findsNothing);
  });

  testWidgets('reports a failed recovery attempt honestly', (tester) async {
    final recovery = _FakeRecoveryService()..error = StateError('boom');
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(counts: const {JournalEntryStatus.failed: 1}),
        ),
        recovery: recovery,
      ),
    );

    await tester.tap(find.text('Retry recovery'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Retry recovery'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Recovery could not run. Nothing was reported as undone.'),
      findsOneWidget,
    );
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('never renders raw ids, reason codes, or paths', (tester) async {
    await tester.pumpWidget(
      wrap(
        AsyncValue.data(
          assessment(
            counts: const {JournalEntryStatus.failed: 1},
            messages: const ['The saved file backup could not be read.'],
            unrestoredSnapshots: 1,
            unknownSnapshots: 1,
          ),
        ),
      ),
    );

    for (final raw in [
      'task-1',
      'secret-target-id',
      'state_changed',
      'reversing',
      'preservedForRecovery',
      '/home/user',
    ]) {
      expect(find.textContaining(raw), findsNothing, reason: raw);
    }
  });
}
