import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/notes_service.dart';

import '../../helpers/cancellation_test_context.dart';

void main() {
  late CancellationTestContext context;

  setUp(() async {
    context = await CancellationTestContext.create();
  });

  tearDown(() async {
    await context.dispose();
  });

  Future<void> seedAudit() async {
    await context.database.agentToolCallDao.insertToolCall(
      AgentToolCallsCompanion.insert(
        id: 'call-1',
        taskId: context.task.id,
        toolName: 'read_file',
        argumentsJson: '{}',
        startedAt: DateTime.now(),
      ),
    );
    await context.database.agentEventDao.insertEvent(
      AgentEventsCompanion.insert(
        id: 'event-1',
        taskId: context.task.id,
        sequence: 1,
        eventType: AgentEventType.toolStarted,
        description: 'Running read_file',
        toolCallId: const Value('call-1'),
        startedAt: DateTime.now(),
      ),
    );
  }

  group('eligibility', () {
    test('cleans a cancelled task and its linked messages', () async {
      await seedAudit();
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.removedMessages, 2);
      expect(result.historyRemoved, isTrue);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNull,
      );
      expect(
        await context.database.conversationDao.findMessageById(
          context.userMessage.id,
        ),
        isNull,
      );
      expect(
        await context.database.conversationDao.findMessageById(
          context.assistantMessage.id,
        ),
        isNull,
      );
      expect(
        await context.database.conversationDao.findById(
          context.conversation.id,
        ),
        isNotNull,
        reason: 'The conversation itself is never retired',
      );
      expect(
        await context.database.agentEventDao.getForTask(context.task.id),
        isEmpty,
      );
      expect(
        await context.database.agentToolCallDao.getForTask(context.task.id),
        isEmpty,
      );
    });

    test('rejects a completed task without calling reversal', () async {
      final counting = CountingReversalService(context.reversal);
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: counting,
      );
      await context.tasks.markRunning(context.task.id);
      await context.tasks.markCompleted(
        context.task.id,
        goalOutcome: GoalOutcome.allConfirmed,
      );

      final result = await cleanup.cleanUp(taskId: context.task.id);

      expect(result.status, CancellationCleanupStatus.notCancelled);
      expect(counting.calls, 0);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('rejects a running task', () async {
      await context.tasks.markRunning(context.task.id);

      final result = await context.cleanup.cleanUp(taskId: context.task.id);

      expect(result.status, CancellationCleanupStatus.notCancelled);
      expect(
        await context.database.conversationDao.findMessageById(
          context.userMessage.id,
        ),
        isNotNull,
      );
    });

    test('is a no-op for a missing task', () async {
      final counting = CountingReversalService(context.reversal);
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: counting,
      );
      await context.database.agentTaskDao.deleteTask(context.task.id);

      final result = await cleanup.cleanUp(taskId: context.task.id);

      expect(result.status, CancellationCleanupStatus.alreadyCleaned);
      expect(counting.calls, 0);
    });

    test('a second call reports already cleaned', () async {
      await context.markCancelled();
      final first = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );
      final second = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(first.status, CancellationCleanupStatus.cleaned);
      expect(second.status, CancellationCleanupStatus.alreadyCleaned);
      expect(second.removedMessages, 0);
    });

    test('keeps other messages in the same conversation', () async {
      final other = await context.conversations.saveUserMessage(
        context.conversation.id,
        'A different interaction',
      );
      await context.markCancelled();

      await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(
        await context.database.conversationDao.findMessageById(other.id),
        isNotNull,
      );
    });
  });

  group('reversal', () {
    test('reverses Notes actions before deleting the task', () async {
      final note = await context.notes.createNote(
        content: 'remember me',
        journal: JournalContext(taskId: context.task.id),
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.reversal.reversed, 1);
      expect(await context.database.notesDao.findById(note.id), isNull);
      expect(
        await context.database.domainActionJournalDao.getForTask(
          context.task.id,
        ),
        isEmpty,
      );
    });

    test('reverses filesystem actions and discards snapshots', () async {
      await context.fileSystem.writeText('a.txt', 'old');
      await context.runFilesystemTool('edit_file', {
        'path': 'a.txt',
        'old_text': 'old',
        'new_text': 'new',
      });
      expect(await context.fileSystem.readText('a.txt'), 'new');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      expect(snapshots, isNotEmpty);
      final locators = snapshots.map((snapshot) => snapshot.snapshotPath);
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.reversal.reversed, 1);
      expect(result.removedSnapshotRows, snapshots.length);
      expect(result.discardedSnapshotFiles, snapshots.length);
      expect(await context.fileSystem.readText('a.txt'), 'old');
      expect(
        await context.database.fileSnapshotDao.getForTask(context.task.id),
        isEmpty,
      );
      for (final locator in locators) {
        expect(await context.storage.exists(locator), isFalse);
      }
    });

    test(
      'keeps a user-changed note, records a report, and cleans up',
      () async {
        final note = await context.notes.createNote(
          content: 'original',
          journal: JournalContext(taskId: context.task.id),
        );
        await context.notes.updateNote(note.id, content: 'user change');
        await context.markCancelled();

        final result = await context.cleanup.cleanUp(
          taskId: context.task.id,
          snapshotStorage: context.storage,
        );

        expect(result.status, CancellationCleanupStatus.cleaned);
        expect(result.reversal.skipped, 1);
        expect(
          (await context.database.notesDao.findById(note.id))?.content,
          'user change',
        );
        expect(
          await context.database.reversalFailureReportDao.getForTask(
            context.task.id,
          ),
          hasLength(1),
        );
        expect(
          await context.database.agentTaskDao.findById(context.task.id),
          isNull,
        );
      },
    );
  });

  group('changes that cannot be undone', () {
    Future<void> seedCall(
      String id,
      String toolName, {
      String risk = ToolRisk.change,
      bool succeeded = true,
      String resultJson = '{}',
    }) async {
      final calls = context.database.agentToolCallDao;
      await calls.insertToolCall(
        AgentToolCallsCompanion.insert(
          id: id,
          taskId: context.task.id,
          toolName: toolName,
          argumentsJson: '{}',
          riskLevel: Value(risk),
          startedAt: DateTime(2026, 1, 1, 9, 0, int.parse(id)),
        ),
      );
      await calls.complete(
        id,
        resultJson: resultJson,
        errorDetails: succeeded ? null : 'It did not work',
        completedAt: DateTime(2026, 1, 1, 9, 1),
      );
    }

    Future<CancellationCleanupResult> cancel() async {
      await context.markCancelled();
      return context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );
    }

    test('keep the task and are named', () async {
      const changes = [
        'create_transaction',
        'create_reminder',
        'save_memory',
        'delete_event',
      ];
      for (final (index, name) in changes.indexed) {
        await seedCall(
          '${index + 1}',
          name,
          risk: name.startsWith('delete')
              ? ToolRisk.destructive
              : ToolRisk.change,
        );
      }

      final result = await cancel();

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.detail, 'changes_not_undone');
      expect(result.keptChanges, changes);
      expect(result.removedMessages, 0);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('are not claimed for reads, searches and failed calls', () async {
      await seedCall('1', 'list_transactions', risk: ToolRisk.safe);
      await seedCall('2', 'web_search', risk: ToolRisk.external);
      await seedCall('3', 'create_transaction', succeeded: false);

      final result = await cancel();

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.keptChanges, isEmpty);
    });

    test('name a change whose outcome is unknown apart', () async {
      await seedCall('1', 'create_reminder');
      await seedCall(
        '2',
        'create_transaction',
        succeeded: false,
        resultJson: '{"execution":{"outcome":"outcome_unknown"}}',
      );

      final result = await cancel();

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.keptChanges, ['create_reminder']);
      expect(result.unclearChanges, ['create_transaction']);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('do not include a note, which is undone', () async {
      await seedCall('1', 'create_note');

      final result = await cancel();

      expect(result.status, CancellationCleanupStatus.cleaned);
    });
  });
}
