import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/cancellation/cancellation_cleanup_result.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';

import '../../helpers/cancellation_test_context.dart';
import '../../helpers/reversal_test_doubles.dart';

void main() {
  late CancellationTestContext context;

  setUp(() async {
    context = await CancellationTestContext.create();
  });

  tearDown(() async {
    await context.dispose();
  });

  Future<void> seedFilesystemSnapshot(String path, String content) async {
    await context.fileSystem.writeText(path, content);
    await context.runFilesystemTool('edit_file', {
      'path': path,
      'old_text': content,
      'new_text': '$content changed',
    });
  }

  group('journal preservation', () {
    test('preserves a task whose entry fails reversal', () async {
      final handler = RecordingReversalHandler(
        'test',
        result: const ReversalResult.failed(
          reasonCode: 'boom',
          safeMessage: 'Could not undo.',
        ),
      );
      final reversal = JournalReversalService(
        journal: context.database.domainActionJournalDao,
        reports: context.database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry([handler]),
      );
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: reversal,
      );
      await context.fileSystem.writeText('kept.txt', 'kept');
      final snapshot = await context.snapshots.capture(
        taskId: context.task.id,
        path: 'kept.txt',
        workspaceId: context.workspaceId,
      );
      await context.database.domainActionJournalDao.insertEntry(
        journalEntry(id: 'entry-1', taskId: context.task.id, domain: 'test'),
      );
      await context.markCancelled();

      final result = await cleanup.cleanUp(taskId: context.task.id);

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.preservedJournalEntries, 1);
      expect(handler.reversedEntries, hasLength(1));
      expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      expect(
        await context.database.fileSnapshotDao.findById(snapshot.id),
        isNotNull,
      );
      final entry = await context.database.domainActionJournalDao.findById(
        'entry-1',
      );
      expect(entry?.status, JournalEntryStatus.failed);
      expect(
        await context.database.reversalFailureReportDao.getForTask(
          context.task.id,
        ),
        hasLength(1),
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
      expect(
        await context.database.conversationDao.findMessageById(
          context.userMessage.id,
        ),
        isNotNull,
      );
    });

    test('preserves a reversing entry and never retries it', () async {
      final handler = RecordingReversalHandler('test');
      final reversal = JournalReversalService(
        journal: context.database.domainActionJournalDao,
        reports: context.database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry([handler]),
      );
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: reversal,
      );
      await context.fileSystem.writeText('kept.txt', 'kept');
      final snapshot = await context.snapshots.capture(
        taskId: context.task.id,
        path: 'kept.txt',
        workspaceId: context.workspaceId,
      );
      await context.database.domainActionJournalDao.insertEntry(
        journalEntry(
          id: 'entry-1',
          taskId: context.task.id,
          domain: 'test',
          status: JournalEntryStatus.reversing,
        ),
      );
      await context.markCancelled();

      final result = await cleanup.cleanUp(taskId: context.task.id);

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(handler.reversedEntries, isEmpty);
      expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      expect(
        await context.database.fileSnapshotDao.findById(snapshot.id),
        isNotNull,
      );
      expect(
        await context.database.domainActionJournalDao.findById('entry-1'),
        isNotNull,
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('never touches another task journal or report', () async {
      final secondTask = await context.createTask(userRequest: 'Second');
      final secondNote = await context.notes.createNote(
        content: 'second',
        journal: JournalContext(taskId: secondTask.id),
      );
      await context.markCancelled();

      await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(
        await context.database.agentTaskDao.findById(secondTask.id),
        isNotNull,
      );
      expect(
        await context.database.notesDao.findById(secondNote.id),
        isNotNull,
      );
      expect(
        await context.database.domainActionJournalDao.getForTask(secondTask.id),
        hasLength(1),
      );
    });
  });

  group('snapshot cleanup', () {
    test('preserves legacy snapshots', () async {
      await context.fileSystem.writeText('legacy.txt', 'legacy');
      final snapshot = await context.snapshots.capture(
        taskId: context.task.id,
        path: 'legacy.txt',
        workspaceId: context.workspaceId,
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.detail, 'legacy_snapshots');
      expect(result.preservedSnapshotRows, 1);
      expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      expect(
        await context.database.fileSnapshotDao.findById(snapshot.id),
        isNotNull,
      );
    });

    test('preserves when snapshot storage is unavailable', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(taskId: context.task.id);

      expect(result.status, CancellationCleanupStatus.snapshotCleanupFailed);
      expect(result.detail, 'snapshot_storage_unavailable');
      expect(result.preservedSnapshotRows, snapshots.length);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('preserves rows and task when storage deletion fails', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      await context.markCancelled();
      final failing = FailingStorage(context.storage);

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: failing,
      );

      expect(result.status, CancellationCleanupStatus.snapshotCleanupFailed);
      expect(result.detail, 'snapshot_storage_delete_failed');
      expect(result.discardedSnapshotFiles, 0);
      expect(
        await context.database.fileSnapshotDao.getForTask(context.task.id),
        hasLength(snapshots.length),
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('reports partial storage deletion honestly', () async {
      await seedFilesystemSnapshot('a.txt', 'aaa');
      await seedFilesystemSnapshot('b.txt', 'bbb');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      expect(snapshots.length, greaterThanOrEqualTo(2));
      await context.markCancelled();
      final failing = FailingStorage(context.storage, failAfter: 1);

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: failing,
      );

      expect(result.status, CancellationCleanupStatus.snapshotCleanupFailed);
      expect(result.discardedSnapshotFiles, 1);
      expect(result.removedSnapshotRows, 0);
      expect(result.preservedSnapshotRows, snapshots.length);
      expect(
        await context.database.fileSnapshotDao.getForTask(context.task.id),
        hasLength(snapshots.length),
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('keeps another task snapshots and storage', () async {
      final secondTask = await context.createTask(userRequest: 'Second');
      await context.fileSystem.writeText('second.txt', 'second');
      final secondSnapshot = await context.snapshots.capture(
        taskId: secondTask.id,
        path: 'second.txt',
        workspaceId: context.workspaceId,
      );
      await seedFilesystemSnapshot('a.txt', 'old');
      await context.markCancelled();

      await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(
        await context.database.fileSnapshotDao.findById(secondSnapshot.id),
        isNotNull,
      );
      expect(await context.storage.exists(secondSnapshot.snapshotPath), isTrue);
    });

    test(
      'preserves a legacy snapshot when another snapshot is journal-linked',
      () async {
        await context.fileSystem.writeText('legacy.txt', 'legacy');
        final legacy = await context.snapshots.capture(
          taskId: context.task.id,
          path: 'legacy.txt',
          workspaceId: context.workspaceId,
        );
        await seedFilesystemSnapshot('a.txt', 'old');
        expect(
          await context.database.fileSnapshotDao.getForTask(context.task.id),
          hasLength(2),
        );
        await context.markCancelled();

        final result = await context.cleanup.cleanUp(
          taskId: context.task.id,
          snapshotStorage: context.storage,
        );

        expect(result.status, CancellationCleanupStatus.preservedForRecovery);
        expect(result.detail, 'legacy_snapshots');
        expect(await context.storage.exists(legacy.snapshotPath), isTrue);
        expect(
          await context.database.fileSnapshotDao.findById(legacy.id),
          isNotNull,
        );
        expect(
          await context.database.agentTaskDao.findById(context.task.id),
          isNotNull,
        );
      },
    );

    test('preserves when journal metadata is invalid', () async {
      await context.fileSystem.writeText('x.txt', 'x');
      final snapshot = await context.snapshots.capture(
        taskId: context.task.id,
        path: 'x.txt',
        workspaceId: context.workspaceId,
      );
      await context.database.domainActionJournalDao.insertEntry(
        journalEntry(
          id: 'entry-1',
          taskId: context.task.id,
          domain: 'filesystem',
          action: 'write',
          targetId: 'x.txt',
          priorStateJson: 'not valid json',
        ),
      );
      await context.markCancelled();
      final reversal = EntryDeletingReversalService(
        context.database.domainActionJournalDao,
        'entry-1',
      );
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: reversal,
      );

      final result = await cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.detail, 'journal_metadata_invalid');
      expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      expect(
        await context.database.fileSnapshotDao.findById(snapshot.id),
        isNotNull,
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('preserves a snapshot whose reversal was skipped', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      expect(snapshots, isNotEmpty);
      // A newer user change makes the reversal handler keep the file.
      await context.fileSystem.writeText('a.txt', 'user content');
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.detail, 'reversal_skipped');
      expect(result.reversal.skipped, 1);
      expect(await context.fileSystem.readText('a.txt'), 'user content');
      for (final snapshot in snapshots) {
        expect(
          await context.database.fileSnapshotDao.findById(snapshot.id),
          isNotNull,
        );
        expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      }
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
      expect(
        await context.database.reversalFailureReportDao.getForTask(
          context.task.id,
        ),
        hasLength(1),
      );
    });

    test('repeated cleanup never deletes preserved recovery data', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      await context.fileSystem.writeText('a.txt', 'user content');
      await context.markCancelled();

      final first = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );
      final second = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(first.status, CancellationCleanupStatus.preservedForRecovery);
      expect(first.detail, 'reversal_skipped');
      expect(second.status, CancellationCleanupStatus.preservedForRecovery);
      expect(second.detail, 'legacy_snapshots');
      for (final snapshot in snapshots) {
        expect(
          await context.database.fileSnapshotDao.findById(snapshot.id),
          isNotNull,
        );
        expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      }
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('does not count a snapshot whose delete left the file', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: StubbornStorage(context.storage),
      );

      expect(result.status, CancellationCleanupStatus.snapshotCleanupFailed);
      expect(result.detail, 'snapshot_storage_still_exists');
      expect(result.discardedSnapshotFiles, 0);
      expect(
        await context.database.fileSnapshotDao.getForTask(context.task.id),
        hasLength(snapshots.length),
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
      for (final snapshot in snapshots) {
        expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      }
    });
  });

  group('message ownership', () {
    test('rejects a message from another conversation', () async {
      final otherConversation = await context.conversations
          .createConversation();
      final otherAssistant = await context.conversations.startAssistantMessage(
        otherConversation.id,
      );
      final freshUser = await context.conversations.saveUserMessage(
        context.conversation.id,
        'fresh request',
      );
      final task = await context.createTask(
        conversationId: context.conversation.id,
        userMessageId: freshUser.id,
        assistantMessageId: otherAssistant.id,
      );
      await context.tasks.markCancelled(task.id);

      final result = await context.cleanup.cleanUp(
        taskId: task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.ownershipRejected);
      expect(result.detail, 'message_conversation_mismatch');
      expect(await context.database.agentTaskDao.findById(task.id), isNotNull);
      expect(
        await context.database.conversationDao.findMessageById(
          otherAssistant.id,
        ),
        isNotNull,
      );
      expect(
        await context.database.conversationDao.findMessageById(freshUser.id),
        isNotNull,
      );
    });

    test('rejects a message with the wrong role', () async {
      final task = await context.createTask(
        conversationId: context.conversation.id,
        userMessageId: context.assistantMessage.id,
      );
      await context.tasks.markCancelled(task.id);

      final result = await context.cleanup.cleanUp(taskId: task.id);

      expect(result.status, CancellationCleanupStatus.ownershipRejected);
      expect(result.detail, 'message_role_mismatch');
      expect(
        await context.database.conversationDao.findMessageById(
          context.assistantMessage.id,
        ),
        isNotNull,
      );
    });

    test('rejects a message referenced by another task', () async {
      final otherTask = await context.createTask(
        userMessageId: context.userMessage.id,
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.ownershipRejected);
      expect(result.detail, 'message_referenced_by_another_task');
      expect(
        await context.database.conversationDao.findMessageById(
          context.userMessage.id,
        ),
        isNotNull,
      );
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
      expect(
        await context.database.agentTaskDao.findById(otherTask.id),
        isNotNull,
      );
    });

    test('rejects ownership before discarding snapshots', () async {
      final task = await context.createTask(
        conversationId: context.conversation.id,
        userMessageId: context.assistantMessage.id,
      );
      await context.fileSystem.writeText('x.txt', 'x');
      final snapshot = await context.snapshots.capture(
        taskId: task.id,
        path: 'x.txt',
        workspaceId: context.workspaceId,
      );
      await context.tasks.markCancelled(task.id);

      final result = await context.cleanup.cleanUp(
        taskId: task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.ownershipRejected);
      expect(result.discardedSnapshotFiles, 0);
      expect(await context.storage.exists(snapshot.snapshotPath), isTrue);
      expect(
        await context.database.fileSnapshotDao.findById(snapshot.id),
        isNotNull,
      );
    });

    test('tolerates a linked message that is already gone', () async {
      await context.database.conversationDao.deleteMessageById(
        context.userMessage.id,
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.removedMessages, 1);
      expect(
        await context.database.conversationDao.findMessageById(
          context.assistantMessage.id,
        ),
        isNull,
      );
    });

    test('cleans a task with no linked messages', () async {
      final task = await context.createTask();
      await context.tasks.markCancelled(task.id);

      final result = await context.cleanup.cleanUp(taskId: task.id);

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.removedMessages, 0);
      expect(await context.database.agentTaskDao.findById(task.id), isNull);
    });

    test('removes a soft-deleted linked message under hard deletion', () async {
      await context.database.conversationDao.updateMessage(
        context.userMessage.id,
        deletedAt: Value(DateTime.now()),
      );
      await context.markCancelled();

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(
        await context.database.conversationDao.findMessageById(
          context.userMessage.id,
        ),
        isNull,
      );
    });
  });

  group('transaction, retry, and races', () {
    test('rolls back message deletion when task deletion fails', () async {
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: context.reversal,
        tasks: FailingDeleteTaskDao(context.database),
      );
      await context.markCancelled();

      final result = await cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.databaseCleanupFailed);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
      expect(
        await context.database.conversationDao.findMessageById(
          context.userMessage.id,
        ),
        isNotNull,
      );
      expect(
        await context.database.conversationDao.findMessageById(
          context.assistantMessage.id,
        ),
        isNotNull,
      );
    });

    test('retries safely after reversal already completed', () async {
      final note = await context.notes.createNote(
        content: 'note',
        journal: JournalContext(taskId: context.task.id),
      );
      await context.markCancelled();
      await context.reversal.reverseTaskActions(
        taskId: context.task.id,
        conversationId: context.conversation.id,
      );

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.reversal.reversed, 0);
      expect(await context.database.notesDao.findById(note.id), isNull);
    });

    test('retries safely after snapshot storage was already deleted', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      await context.markCancelled();
      await context.reversal.reverseTaskActions(
        taskId: context.task.id,
        conversationId: context.conversation.id,
      );
      for (final snapshot in snapshots) {
        await context.storage.delete(snapshot.snapshotPath);
      }

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.discardedSnapshotFiles, 0);
      expect(result.removedSnapshotRows, snapshots.length);
    });

    test('cleans up after a crash between successful reversal and snapshot '
        'deletion', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      expect(snapshots, isNotEmpty);
      await context.markCancelled();

      // Simulate the process dying after reversal resolved and deleted the
      // journal entry, but before T10 discarded the snapshots.
      final summary = await context.reversal.reverseTaskActions(
        taskId: context.task.id,
        conversationId: context.conversation.id,
      );
      expect(summary.reversed, 1);
      expect(
        await context.database.domainActionJournalDao.getForTask(
          context.task.id,
        ),
        isEmpty,
      );
      for (final snapshot in snapshots) {
        expect(
          (await context.database.fileSnapshotDao.findById(snapshot.id))
              ?.restoredAt,
          isNotNull,
          reason: 'Successful reversal marks the snapshot restored',
        );
      }

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(result.discardedSnapshotFiles, snapshots.length);
      expect(result.removedSnapshotRows, snapshots.length);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNull,
      );
    });

    test(
      'conservatively preserves an unrestored snapshot after a crash',
      () async {
        // A no-op edit produces a journaled action whose prior and expected
        // states match, so reversal verifies but never restores the snapshot.
        await context.fileSystem.writeText('a.txt', 'same');
        await context.runFilesystemTool('edit_file', {
          'path': 'a.txt',
          'old_text': 'same',
          'new_text': 'same',
        });
        final snapshots = await context.database.fileSnapshotDao.getForTask(
          context.task.id,
        );
        expect(snapshots, isNotEmpty);
        await context.markCancelled();
        final summary = await context.reversal.reverseTaskActions(
          taskId: context.task.id,
          conversationId: context.conversation.id,
        );
        expect(summary.reversed, 1);
        for (final snapshot in snapshots) {
          expect(
            (await context.database.fileSnapshotDao.findById(snapshot.id))
                ?.restoredAt,
            isNull,
            reason: 'No restore was needed for an unchanged path',
          );
        }

        final result = await context.cleanup.cleanUp(
          taskId: context.task.id,
          snapshotStorage: context.storage,
        );

        // Without durable resolution metadata this is indistinguishable from
        // a legacy snapshot, so it is kept rather than guessed about.
        expect(result.status, CancellationCleanupStatus.preservedForRecovery);
        expect(result.detail, 'legacy_snapshots');
        expect(
          await context.database.fileSnapshotDao.getForTask(context.task.id),
          hasLength(snapshots.length),
        );
        expect(
          await context.database.agentTaskDao.findById(context.task.id),
          isNotNull,
        );
      },
    );

    test('two service instances clean the interaction exactly once', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      final snapshots = await context.database.fileSnapshotDao.getForTask(
        context.task.id,
      );
      expect(snapshots, isNotEmpty);
      final countingStorage = CountingStorage(context.storage);
      await context.markCancelled();
      final first = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: context.reversal,
      );
      final second = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: context.reversal,
      );

      final results = await Future.wait([
        first.cleanUp(
          taskId: context.task.id,
          snapshotStorage: countingStorage,
        ),
        second.cleanUp(
          taskId: context.task.id,
          snapshotStorage: countingStorage,
        ),
      ]);

      expect(
        results
            .where((r) => r.status == CancellationCleanupStatus.cleaned)
            .length,
        1,
      );
      expect(
        results
            .where((r) => r.status == CancellationCleanupStatus.alreadyCleaned)
            .length,
        1,
      );
      expect(countingStorage.actualDeletes, snapshots.length);
      expect(
        results.fold<int>(0, (sum, r) => sum + r.discardedSnapshotFiles),
        snapshots.length,
      );
    });

    test('preserves the task when a snapshot appears during cleanup', () async {
      await seedFilesystemSnapshot('a.txt', 'old');
      await context.markCancelled();
      FileSnapshot? injected;
      final injecting = InjectingStorage(context.storage, () async {
        await context.fileSystem.writeText('late.txt', 'late');
        injected = await context.snapshots.capture(
          taskId: context.task.id,
          path: 'late.txt',
          workspaceId: context.workspaceId,
        );
      });

      final result = await context.cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: injecting,
      );

      expect(result.status, CancellationCleanupStatus.preservedForRecovery);
      expect(result.detail, 'snapshots_appeared_during_cleanup');
      expect(injected, isNotNull);
      expect(
        await context.database.fileSnapshotDao.findById(injected!.id),
        isNotNull,
      );
      expect(await context.storage.exists(injected!.snapshotPath), isTrue);
      expect(
        await context.database.agentTaskDao.findById(context.task.id),
        isNotNull,
      );
    });

    test('does not delete a message added during cleanup', () async {
      final gated = GatedReversalService(context.reversal);
      final cleanup = CancellationTestContext.buildCleanup(
        database: context.database,
        reversal: gated,
      );
      await context.markCancelled();

      final future = cleanup.cleanUp(
        taskId: context.task.id,
        snapshotStorage: context.storage,
      );
      await gated.started.future;
      final added = await context.conversations.saveUserMessage(
        context.conversation.id,
        'A new message',
      );
      gated.release();
      final result = await future;

      expect(result.status, CancellationCleanupStatus.cleaned);
      expect(
        await context.database.conversationDao.findMessageById(added.id),
        isNotNull,
      );
    });
  });
}
