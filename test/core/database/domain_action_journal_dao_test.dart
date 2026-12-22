import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/domain_action_journal_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late DomainActionJournalDao dao;
  late String taskId;

  setUp(() async {
    database = createTestDatabase();
    dao = database.domainActionJournalDao;
    final workspace = await WorkspaceRepository(database.workspaceDao).add(
      name: 'Workspace',
      rootUri: 'content://tree/workspace',
    );
    final task = await AgentTaskRepository(database.agentTaskDao).create(
      userRequest: 'Journal test',
      workspaceId: workspace.id,
    );
    taskId = task.id;
  });

  tearDown(() async {
    await database.close();
  });

  DomainActionJournalCompanion entry(
    String id, {
    String status = JournalEntryStatus.pending,
  }) {
    return DomainActionJournalCompanion.insert(
      id: id,
      taskId: taskId,
      domain: 'notes',
      action: 'update',
      targetId: 'note-1',
      priorStateJson: const Value('{"title":"before"}'),
      expectedStateJson: '{"title":"after"}',
      status: Value(status),
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  test('inserts and reads an entry', () async {
    await dao.insertEntry(entry('journal-1'));

    final stored = await dao.findById('journal-1');
    expect(stored, isNotNull);
    expect(stored!.taskId, taskId);
    expect(stored.domain, 'notes');
    expect(stored.action, 'update');
    expect(stored.targetId, 'note-1');
    expect(stored.priorStateJson, '{"title":"before"}');
    expect(stored.expectedStateJson, '{"title":"after"}');
    expect(stored.status, JournalEntryStatus.pending);
    expect(stored.attempts, 0);
    expect(stored.resolvedAt, isNull);
  });

  test('returns entries in deterministic creation order', () async {
    await dao.insertEntry(entry('journal-b'));
    await dao.insertEntry(entry('journal-a'));

    final rows = await dao.getForTask(taskId);

    expect(rows.map((row) => row.id), ['journal-b', 'journal-a']);
    expect(rows.map((row) => row.creationOrder), [1, 2]);
  });

  test('persists status transitions and attempts', () async {
    await dao.insertEntry(entry('journal-1'));

    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.reversing,
      incrementAttempts: true,
    );
    var stored = await dao.findById('journal-1');
    expect(stored!.status, JournalEntryStatus.reversing);
    expect(stored.attempts, 1);

    final resolvedAt = DateTime.utc(2026, 1, 2);
    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.failed,
      incrementAttempts: true,
      resolvedAt: resolvedAt,
      errorDetails: 'State changed after the task',
    );
    stored = await dao.findById('journal-1');
    expect(stored!.status, JournalEntryStatus.failed);
    expect(stored.attempts, 2);
    expect(stored.resolvedAt!.isAtSameMomentAs(resolvedAt), isTrue);
    expect(stored.errorDetails, 'State changed after the task');
  });

  test('the database rejects an invalid status', () async {
    await expectLater(
      dao.insertEntry(entry('journal-1', status: 'not-a-status')),
      throwsA(
        predicate(
          (error) => error.toString().toUpperCase().contains('CHECK'),
        ),
      ),
    );
  });

  test('a pending entry cannot be removed by deleting its task', () async {
    await dao.insertEntry(entry('journal-1'));

    await expectLater(
      database.agentTaskDao.deleteTask(taskId),
      throwsA(
        predicate(
          (error) =>
              error.toString().toUpperCase().contains('FOREIGN KEY'),
        ),
      ),
    );

    final rows = await dao.getForTask(taskId);
    expect(rows.map((row) => row.id), ['journal-1']);
    expect(await database.agentTaskDao.findById(taskId), isNotNull);
  });

  test('a reversing entry cannot be removed by deleting its task', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.reversing,
      incrementAttempts: true,
    );

    await expectLater(
      database.agentTaskDao.deleteTask(taskId),
      throwsA(
        predicate(
          (error) =>
              error.toString().toUpperCase().contains('FOREIGN KEY'),
        ),
      ),
    );

    expect(await dao.getForTask(taskId), hasLength(1));
    expect(await database.agentTaskDao.findById(taskId), isNotNull);
  });

  test('a pending entry cannot be deleted', () async {
    await dao.insertEntry(entry('journal-1'));

    expect(await dao.deleteEntry('journal-1'), 0);
    expect(await dao.findById('journal-1'), isNotNull);
  });

  test('a reversing entry cannot be deleted without resolution', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus('journal-1', status: JournalEntryStatus.reversing);

    expect(await dao.deleteEntry('journal-1'), 0);
    expect(await dao.findById('journal-1'), isNotNull);
  });

  test('a resolved reversing entry can be deleted', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.reversing,
      resolvedAt: DateTime.utc(2026, 1, 3),
    );

    expect(await dao.deleteEntry('journal-1'), 1);
    expect(await dao.findById('journal-1'), isNull);
  });

  test('a failed entry cannot be deleted without resolution', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus('journal-1', status: JournalEntryStatus.failed);

    expect(await dao.deleteEntry('journal-1'), 0);
    expect(await dao.findById('journal-1'), isNotNull);
  });

  test('a resolved failed entry can be deleted after recording', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.failed,
      resolvedAt: DateTime.utc(2026, 1, 3),
    );

    expect(await dao.deleteEntry('journal-1'), 1);
  });

  test('a skipped entry cannot be deleted without resolution', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus('journal-1', status: JournalEntryStatus.skipped);

    expect(await dao.deleteEntry('journal-1'), 0);
    expect(await dao.findById('journal-1'), isNotNull);
  });

  test('a resolved skipped entry can be deleted after recording', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.skipped,
      resolvedAt: DateTime.utc(2026, 1, 3),
    );

    expect(await dao.deleteEntry('journal-1'), 1);
  });

  test('task deletion stays blocked while any journal entry remains', () async {
    await dao.insertEntry(entry('journal-1'));
    await dao.updateStatus(
      'journal-1',
      status: JournalEntryStatus.failed,
      resolvedAt: DateTime.utc(2026, 1, 3),
    );

    await expectLater(
      database.agentTaskDao.deleteTask(taskId),
      throwsA(
        predicate(
          (error) =>
              error.toString().toUpperCase().contains('FOREIGN KEY'),
        ),
      ),
    );

    expect(await dao.deleteEntry('journal-1'), 1);
    expect(await database.agentTaskDao.deleteTask(taskId), 1);
  });

  test(
    'reports blocking entries for pending, reversing, or preserved failed',
    () async {
      await dao.insertEntry(entry('pending'));
      expect(await dao.hasBlockingEntries(taskId), isTrue);

      await dao.updateStatus('pending', status: JournalEntryStatus.reversing);
      expect(await dao.hasBlockingEntries(taskId), isTrue);

      await dao.updateStatus('pending', status: JournalEntryStatus.failed);
      expect(await dao.hasBlockingEntries(taskId), isTrue);

      await dao.updateStatus('pending', status: JournalEntryStatus.skipped);
      expect(await dao.hasBlockingEntries(taskId), isFalse);
    },
  );

  group('claimForReversal', () {
    test('claims a pending entry and increments attempts atomically', () async {
      await dao.insertEntry(entry('journal-1'));

      final claimed = await dao.claimForReversal(
        id: 'journal-1',
        taskId: taskId,
      );

      expect(claimed, isNotNull);
      expect(claimed!.id, 'journal-1');
      expect(claimed.status, JournalEntryStatus.reversing);
      expect(claimed.attempts, 1);
      final stored = await dao.findById('journal-1');
      expect(stored!.status, JournalEntryStatus.reversing);
      expect(stored.attempts, 1);
    });

    test('only one of two competing claims succeeds', () async {
      await dao.insertEntry(entry('journal-1'));

      final results = await Future.wait([
        dao.claimForReversal(id: 'journal-1', taskId: taskId),
        dao.claimForReversal(id: 'journal-1', taskId: taskId),
      ]);

      expect(results.where((result) => result != null), hasLength(1));
      final stored = await dao.findById('journal-1');
      expect(stored!.status, JournalEntryStatus.reversing);
      expect(stored.attempts, 1);
    });

    test('rejects a claim for a different task', () async {
      await dao.insertEntry(entry('journal-1'));

      final claimed = await dao.claimForReversal(
        id: 'journal-1',
        taskId: 'other-task',
      );

      expect(claimed, isNull);
      final stored = await dao.findById('journal-1');
      expect(stored!.status, JournalEntryStatus.pending);
      expect(stored.attempts, 0);
    });

    test('rejects a claim for an entry that is not pending', () async {
      await dao.insertEntry(entry('journal-1'));
      await dao.claimForReversal(id: 'journal-1', taskId: taskId);

      expect(
        await dao.claimForReversal(id: 'journal-1', taskId: taskId),
        isNull,
      );
      expect((await dao.findById('journal-1'))!.attempts, 1);

      await dao.insertEntry(
        entry('journal-2', status: JournalEntryStatus.failed),
      );
      expect(
        await dao.claimForReversal(id: 'journal-2', taskId: taskId),
        isNull,
      );
    });

    test('rejects a claim for a missing entry', () async {
      expect(await dao.claimForReversal(id: 'missing', taskId: taskId), isNull);
    });
  });

  group('claimForRecovery', () {
    test('claims a failed entry and increments attempts atomically', () async {
      await dao.insertEntry(
        entry('journal-1', status: JournalEntryStatus.failed),
      );

      final claimed = await dao.claimForRecovery(
        id: 'journal-1',
        taskId: taskId,
        expectedStatus: JournalEntryStatus.failed,
        expectedAttempts: 0,
      );

      expect(claimed, isNotNull);
      expect(claimed!.status, JournalEntryStatus.reversing);
      expect(claimed.attempts, 1);
    });

    test('claims a reversing entry', () async {
      await dao.insertEntry(
        entry('journal-1', status: JournalEntryStatus.reversing),
      );
      await dao.updateStatus(
        'journal-1',
        status: JournalEntryStatus.reversing,
        incrementAttempts: true,
      );

      final claimed = await dao.claimForRecovery(
        id: 'journal-1',
        taskId: taskId,
        expectedStatus: JournalEntryStatus.reversing,
        expectedAttempts: 1,
      );

      expect(claimed, isNotNull);
      expect(claimed!.attempts, 2);
    });

    test('rejects pending and skipped entries', () async {
      await dao.insertEntry(entry('pending'));

      expect(
        await dao.claimForRecovery(
          id: 'pending',
          taskId: taskId,
          expectedStatus: JournalEntryStatus.failed,
          expectedAttempts: 0,
        ),
        isNull,
      );
      expect((await dao.findById('pending'))!.status, JournalEntryStatus.pending);
    });

    test('rejects a stale attempt count', () async {
      await dao.insertEntry(
        entry('journal-1', status: JournalEntryStatus.failed),
      );

      final claimed = await dao.claimForRecovery(
        id: 'journal-1',
        taskId: taskId,
        expectedStatus: JournalEntryStatus.failed,
        expectedAttempts: 5,
      );

      expect(claimed, isNull);
      expect((await dao.findById('journal-1'))!.attempts, 0);
    });

    test('rejects a claim for a different task', () async {
      await dao.insertEntry(
        entry('journal-1', status: JournalEntryStatus.failed),
      );

      expect(
        await dao.claimForRecovery(
          id: 'journal-1',
          taskId: 'other-task',
          expectedStatus: JournalEntryStatus.failed,
          expectedAttempts: 0,
        ),
        isNull,
      );
    });

    test('only one of two competing claims succeeds', () async {
      await dao.insertEntry(
        entry('journal-1', status: JournalEntryStatus.failed),
      );

      final results = await Future.wait([
        dao.claimForRecovery(
          id: 'journal-1',
          taskId: taskId,
          expectedStatus: JournalEntryStatus.failed,
          expectedAttempts: 0,
        ),
        dao.claimForRecovery(
          id: 'journal-1',
          taskId: taskId,
          expectedStatus: JournalEntryStatus.failed,
          expectedAttempts: 0,
        ),
      ]);

      expect(results.where((result) => result != null), hasLength(1));
      expect((await dao.findById('journal-1'))!.attempts, 1);
    });

    test('rejects a claim for a missing entry', () async {
      expect(
        await dao.claimForRecovery(
          id: 'missing',
          taskId: taskId,
          expectedStatus: JournalEntryStatus.failed,
          expectedAttempts: 0,
        ),
        isNull,
      );
    });

    test('rejects a non-preserved expected status', () async {
      await dao.insertEntry(entry('journal-1'));

      expect(
        () => dao.claimForRecovery(
          id: 'journal-1',
          taskId: taskId,
          expectedStatus: JournalEntryStatus.pending,
          expectedAttempts: 0,
        ),
        throwsArgumentError,
      );
    });
  });
}
