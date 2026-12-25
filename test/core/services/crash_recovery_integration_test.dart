import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/reversal/recovery_assessment.dart';
import 'package:latentspace/core/services/recovery_service.dart';
import 'package:latentspace/features/history/widgets/recovery_card.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late AgentTaskRepository taskRepo;
  late RecoveryService recovery;

  setUp(() {
    db = createTestDatabase();
    taskRepo = AgentTaskRepository(db.agentTaskDao);
    recovery = RecoveryService(db);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'interrupted task with pending journal entry stays uncertain across restarts',
    () async {
      final task = await taskRepo.create(userRequest: 'Create important note');
      await taskRepo.markRunning(task.id);
      await db.agentToolCallDao.insertToolCall(
        AgentToolCallsCompanion.insert(
          id: 'call-1',
          taskId: task.id,
          toolName: 'create_note',
          argumentsJson: '{"title":"Draft"}',
          riskLevel: const Value(ToolRisk.destructive),
          approvalState: const Value(ApprovalState.approved),
          startedAt: DateTime.utc(2026, 12, 25),
          completedAt: Value(DateTime.utc(2026, 12, 25)),
        ),
      );
      await db.domainActionJournalDao.insertEntry(
        DomainActionJournalCompanion.insert(
          id: 'journal-pending',
          taskId: task.id,
          toolCallId: const Value('call-1'),
          domain: 'notes',
          action: 'create',
          targetId: 'note-1',
          expectedStateJson: '{"id":"note-1"}',
          status: const Value(JournalEntryStatus.pending),
          createdAt: DateTime.utc(2026, 12, 25),
          updatedAt: DateTime.utc(2026, 12, 25),
        ),
      );

      final firstRun = await recovery.recoverInterruptedTasks();
      expect(firstRun.recoveredTaskIds, [task.id]);
      expect(firstRun.failedTaskIds, isEmpty);

      // Simulate repeated app restarts: already-recovered task stays untouched
      // with zero duplicate TASK_INTERRUPTED events.
      final secondRun = await recovery.recoverInterruptedTasks();
      expect(secondRun.recoveredTaskIds, isEmpty);
      final thirdRun = await recovery.recoverInterruptedTasks();
      expect(thirdRun.recoveredTaskIds, isEmpty);

      final persisted = await taskRepo.findById(task.id);
      expect(persisted?.status, AgentTaskStatus.interrupted);
      final events = await db.agentEventDao.getForTask(task.id);
      expect(
        events.where((e) => e.eventType == AgentEventType.taskInterrupted),
        hasLength(1),
      );

      final entries = await db.domainActionJournalDao.getForTask(task.id);
      expect(entries.single.status, JournalEntryStatus.pending);

      final assessment = TaskRecoveryAssessment(
        taskId: task.id,
        taskStatus: persisted?.status,
        entryCounts: {JournalEntryStatus.pending: 1},
        safeMessages: const [],
        unrestoredSnapshotRows: 0,
        restoredSnapshotRows: 0,
        missingSnapshotFiles: 0,
        unknownSnapshotFiles: 0,
      );
      expect(assessment.hasUncertainActions, isTrue);
      expect(assessment.needsAttention, isTrue);

      // Completed tool call remains untouched.
      final calls = await db.agentToolCallDao.getForTask(task.id);
      expect(calls, hasLength(1));
      expect(calls.single.id, 'call-1');
    },
  );

  test('one failing task record does not block recovery of other valid tasks',
      () async {
    final first = await taskRepo.create(userRequest: 'Broken task');
    await taskRepo.markRunning(first.id);
    final second = await taskRepo.create(userRequest: 'Healthy task');
    await taskRepo.markRunning(second.id);

    final result = await recovery.recoverInterruptedTasks(
      beforeRecoverTask: (taskId) async {
        if (taskId == first.id) {
          throw StateError('simulated corrupt record');
        }
      },
    );

    expect(result.failedTaskIds, [first.id]);
    expect(result.recoveredTaskIds, [second.id]);
    expect((await taskRepo.findById(first.id))?.status, AgentTaskStatus.running);
    expect(
      (await taskRepo.findById(second.id))?.status,
      AgentTaskStatus.interrupted,
    );
  });

  testWidgets('RecoveryCard displays uncertain outcome warning for pending interrupted task',
      (tester) async {
    final assessment = TaskRecoveryAssessment(
      taskId: 'task-1',
      taskStatus: AgentTaskStatus.interrupted,
      entryCounts: {JournalEntryStatus.pending: 2},
      safeMessages: const [],
      unrestoredSnapshotRows: 0,
      restoredSnapshotRows: 0,
      missingSnapshotFiles: 0,
      unknownSnapshotFiles: 0,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: RecoveryCard(
              taskId: 'task-1',
              assessment: AsyncValue.data(assessment),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('Outcome uncertain'), findsOneWidget);
    expect(
      find.textContaining('2 actions have an uncertain outcome'),
      findsOneWidget,
    );
    expect(find.textContaining('Do not repeat them blindly'), findsOneWidget);
  });
}
