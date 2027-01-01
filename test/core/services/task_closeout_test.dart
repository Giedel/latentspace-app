import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/agent_task_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/services/task_closeout.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';

import '../../helpers/filesystem_tool_test_context.dart';

class _StatusChangingTaskDao extends AgentTaskDao {
  _StatusChangingTaskDao(super.db);

  int reads = 0;

  @override
  Future<AgentTask?> findById(String id) async {
    reads++;
    final task = await super.findById(id);
    if (reads >= 2 && task != null) {
      return task.copyWith(status: AgentTaskStatus.cancelled);
    }
    return task;
  }
}

class _FailingStorage implements SnapshotStorage {
  _FailingStorage(this._inner);

  final SnapshotStorage _inner;

  @override
  Future<void> delete(String locator) async {
    throw const SnapshotStorageException('simulated delete failure');
  }

  @override
  Future<Uint8List> load(String locator) => _inner.load(locator);

  @override
  Future<bool> exists(String locator) => _inner.exists(locator);

  @override
  Future<String> save(String snapshotId, List<int> bytes) =>
      _inner.save(snapshotId, bytes);
}

void main() {
  late FilesystemToolTestContext context;
  late TaskCloseout closeout;

  setUp(() async {
    context = await FilesystemToolTestContext.create();
    closeout = TaskCloseout(
      journal: context.database.domainActionJournalDao,
      snapshots: context.database.fileSnapshotDao,
      storage: context.snapshots.storage,
      tasks: context.database.agentTaskDao,
    );
  });

  tearDown(() async {
    await context.dispose();
  });

  Future<void> seedOverwrite() async {
    await context.fileSystem.writeText('a.txt', 'old');
    await context.runApproved('create_file', {
      'path': 'a.txt',
      'content': 'new',
      'overwrite': true,
    });
  }

  Future<void> markCompleted() async {
    final tasks = AgentTaskRepository(context.database.agentTaskDao);
    await tasks.markRunning(context.taskId);
    await tasks.markCompleted(
      context.taskId,
      goalOutcome: GoalOutcome.allConfirmed,
    );
  }

  Future<DomainActionJournalEntry> seedNotesEntry({
    String status = JournalEntryStatus.pending,
  }) async {
    final now = DateTime.utc(2026, 1, 1);
    final id = 'notes-entry-$status';
    await context.database.domainActionJournalDao.insertEntry(
      DomainActionJournalCompanion.insert(
        id: id,
        taskId: context.taskId,
        domain: 'notes',
        action: 'create',
        targetId: 'note-1',
        expectedStateJson: '{"id":"note-1"}',
        status: Value(status),
        createdAt: now,
        updatedAt: now,
      ),
    );
    return (await context.database.domainActionJournalDao.findById(id))!;
  }

  test(
    'closes a completed task by removing its entries and snapshots',
    () async {
      await seedOverwrite();
      await markCompleted();

      final result = await closeout.closeCompletedTask(context.taskId);

      expect(result.outcome, TaskCloseoutOutcome.closed);
      expect(result.deletedEntries, 1);
      expect(result.deletedSnapshots, 1);
      expect(
        await context.database.domainActionJournalDao.getForTask(
          context.taskId,
        ),
        isEmpty,
      );
      expect(
        await context.database.fileSnapshotDao.getForTask(context.taskId),
        isEmpty,
      );
      expect(await context.snapshotDirectory.list().toList(), isEmpty);
    },
  );

  test('closes a completed task with no entries', () async {
    await markCompleted();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.closed);
    expect(result.deletedEntries, 0);
  });

  test('never closes a task that is still active', () async {
    await seedOverwrite();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.taskNotCompleted);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      hasLength(1),
    );
    expect(
      await context.database.fileSnapshotDao.getForTask(context.taskId),
      hasLength(1),
    );
  });

  test('never closes a cancelled task', () async {
    await seedOverwrite();
    await AgentTaskRepository(context.database.agentTaskDao)
        .markCancelled(context.taskId);

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.taskNotCompleted);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      hasLength(1),
    );
  });

  test('never closes a failed task', () async {
    await seedOverwrite();
    await AgentTaskRepository(context.database.agentTaskDao).markFailed(
      context.taskId,
      goalOutcome: GoalOutcome.notAchieved,
      errorDetails: 'failed',
    );

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.taskNotCompleted);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      hasLength(1),
    );
  });

  test('preserves failed entries and their snapshots', () async {
    await seedOverwrite();
    final entry = (await context.database.domainActionJournalDao.getForTask(
      context.taskId,
    )).single;
    await context.database.domainActionJournalDao.updateStatus(
      entry.id,
      status: 'failed',
    );
    await markCompleted();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.preservedEntries);
    expect(
      await context.database.domainActionJournalDao.findById(entry.id),
      isNotNull,
    );
    expect(
      await context.database.fileSnapshotDao.getForTask(context.taskId),
      hasLength(1),
    );
  });

  test('preserves reversing entries', () async {
    await seedOverwrite();
    final entry = (await context.database.domainActionJournalDao.getForTask(
      context.taskId,
    )).single;
    await context.database.domainActionJournalDao.updateStatus(
      entry.id,
      status: 'reversing',
    );
    await markCompleted();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.preservedEntries);
    expect(
      await context.database.domainActionJournalDao.findById(entry.id),
      isNotNull,
    );
  });

  test('keeps entries when snapshot cleanup fails', () async {
    await seedOverwrite();
    final failing = TaskCloseout(
      journal: context.database.domainActionJournalDao,
      snapshots: context.database.fileSnapshotDao,
      storage: _FailingStorage(context.snapshots.storage),
      tasks: context.database.agentTaskDao,
    );
    await markCompleted();

    final result = await failing.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.snapshotCleanupFailed);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      hasLength(1),
    );
    expect(
      await context.database.fileSnapshotDao.getForTask(context.taskId),
      hasLength(1),
    );
    expect(await context.snapshotDirectory.list().toList(), hasLength(1));
  });

  test('does not clean up when the task stops being completed', () async {
    await seedOverwrite();
    await markCompleted();
    final guarded = TaskCloseout(
      journal: context.database.domainActionJournalDao,
      snapshots: context.database.fileSnapshotDao,
      storage: context.snapshots.storage,
      tasks: _StatusChangingTaskDao(context.database),
    );

    final result = await guarded.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.taskNotCompleted);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      hasLength(1),
    );
    expect(
      await context.database.fileSnapshotDao.getForTask(context.taskId),
      hasLength(1),
    );
    expect(await context.snapshotDirectory.list().toList(), hasLength(1));
  });

  test('never touches another task entries or snapshots', () async {
    await seedOverwrite();
    final otherTask = await AgentTaskRepository(context.database.agentTaskDao)
        .create(userRequest: 'Other', workspaceId: context.workspaceId);
    await context.fileSystem.writeText('other.txt', 'other');
    await context.filesystemActions.recordWrite(
      taskId: otherTask.id,
      path: 'other.txt',
      content: 'other',
    );
    await markCompleted();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.closed);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      isEmpty,
    );
    expect(
      await context.database.domainActionJournalDao.getForTask(otherTask.id),
      hasLength(1),
    );
    expect(
      await context.database.fileSnapshotDao.getForTask(otherTask.id),
      hasLength(1),
    );
  });

  test('closes Notes journal entries of a completed task', () async {
    await seedOverwrite();
    await seedNotesEntry();
    await markCompleted();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.closed);
    expect(result.deletedEntries, 2);
    expect(result.deletedSnapshots, 1);
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      isEmpty,
    );
  });

  test('preserves failed Notes entries and everything else', () async {
    await seedOverwrite();
    final notesEntry = await seedNotesEntry(status: JournalEntryStatus.failed);
    await markCompleted();

    final result = await closeout.closeCompletedTask(context.taskId);

    expect(result.outcome, TaskCloseoutOutcome.preservedEntries);
    expect(result.preservedEntries, 1);
    expect(
      await context.database.domainActionJournalDao.findById(notesEntry.id),
      isNotNull,
    );
    expect(
      await context.database.domainActionJournalDao.getForTask(context.taskId),
      hasLength(2),
    );
    expect(
      await context.database.fileSnapshotDao.getForTask(context.taskId),
      hasLength(1),
    );
  });
}
