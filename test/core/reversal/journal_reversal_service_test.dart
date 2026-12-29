import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/domain_action_journal_dao.dart';
import 'package:latentspace/core/database/daos/reversal_failure_report_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/reversal/journal_reversal_service.dart';
import 'package:latentspace/core/reversal/reversal_handler.dart';
import 'package:latentspace/core/reversal/reversal_handler_registry.dart';

import '../../helpers/reversal_test_doubles.dart';
import '../../helpers/test_database.dart';

/// Journal DAO whose claim always loses, as a competing caller would.
class _LosingClaimJournalDao extends DomainActionJournalDao {
  _LosingClaimJournalDao(super.db);

  @override
  Future<DomainActionJournalEntry?> claimForReversal({
    required String id,
    required String taskId,
  }) async {
    return null;
  }
}

/// Journal DAO whose recovery claim always loses, as a stale screen or a
/// competing caller would.
class _LosingRecoveryClaimJournalDao extends DomainActionJournalDao {
  _LosingRecoveryClaimJournalDao(super.db);

  @override
  Future<DomainActionJournalEntry?> claimForRecovery({
    required String id,
    required String taskId,
    required String expectedStatus,
    required int expectedAttempts,
  }) async {
    return null;
  }
}

/// Journal DAO whose resolved-entry deletion never applies.
class _NonDeletingJournalDao extends DomainActionJournalDao {
  _NonDeletingJournalDao(super.db);

  @override
  Future<int> deleteEntry(String id) async => 0;
}

/// Report DAO that fails every insert.
class _ThrowingReportDao extends ReversalFailureReportDao {
  _ThrowingReportDao(super.db);

  @override
  Future<void> insertReport(ReversalFailureReportsCompanion report) async {
    throw StateError('simulated report failure');
  }
}

/// Journal DAO whose claim throws for one specific entry.
class _ThrowingClaimJournalDao extends DomainActionJournalDao {
  _ThrowingClaimJournalDao(super.db, {required this.failingId});

  final String failingId;

  @override
  Future<DomainActionJournalEntry?> claimForReversal({
    required String id,
    required String taskId,
  }) {
    if (id == failingId) {
      throw StateError('simulated claim failure');
    }
    return super.claimForReversal(id: id, taskId: taskId);
  }
}

void main() {
  late AppDatabase database;
  late String taskId;
  late String workspaceId;

  setUp(() async {
    database = createTestDatabase();
    final workspace = await WorkspaceRepository(database.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
    workspaceId = workspace.id;
    final task = await AgentTaskRepository(database.agentTaskDao)
        .create(userRequest: 'Reversal test', workspaceId: workspace.id);
    taskId = task.id;
  });

  tearDown(() async {
    await database.close();
  });

  JournalReversalService serviceWith(List<ReversalHandler> handlers) {
    return JournalReversalService(
      journal: database.domainActionJournalDao,
      reports: database.reversalFailureReportDao,
      handlers: ReversalHandlerRegistry(handlers),
    );
  }

  test('an empty journal produces a zero summary', () async {
    final summary = await serviceWith([RecordingReversalHandler('notes')])
        .reverseTaskActions(taskId: taskId);

    expect(summary.reversed, 0);
    expect(summary.skipped, 0);
    expect(summary.failed, 0);
    expect(summary.unresolved, 0);
    expect(summary.hasKeptActions, isFalse);
  });

  test('reverses entries newest-first and deletes them', () async {
    final journal = database.domainActionJournalDao;
    await journal.insertEntry(journalEntry(id: 'a', taskId: taskId));
    await journal.insertEntry(journalEntry(id: 'b', taskId: taskId));
    await journal.insertEntry(journalEntry(id: 'c', taskId: taskId));
    final handler = RecordingReversalHandler('notes');

    final summary = await serviceWith([handler])
        .reverseTaskActions(taskId: taskId);

    expect(handler.reversedEntries.map((entry) => entry.id), ['c', 'b', 'a']);
    expect(await journal.getForTask(taskId), isEmpty);
    expect(summary.reversed, 3);
    expect(summary.skipped, 0);
    expect(summary.failed, 0);
    expect(summary.unresolved, 0);
    expect(await database.reversalFailureReportDao.getForTask(taskId), isEmpty);
  });

  test(
    'a failed reversal writes a durable report and preserves the entry',
    () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(id: 'entry-1', taskId: taskId, targetId: 'note-1'),
      );
      final before = await journal.findById('entry-1');
      final handler = RecordingReversalHandler(
        'notes',
        result: const ReversalResult.failed(
          reasonCode: 'state_conflict',
          safeMessage: 'The note changed after the task.',
        ),
      );

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: taskId, conversationId: 'conversation-1');

      final preserved = await journal.findById('entry-1');
      expect(preserved, isNotNull);
      expect(preserved!.status, JournalEntryStatus.failed);
      expect(preserved.resolvedAt, isNull);
      expect(preserved.priorStateJson, before!.priorStateJson);
      expect(preserved.expectedStateJson, before.expectedStateJson);
      expect(summary.failed, 1);
      expect(summary.reversed, 0);
      expect(summary.unresolved, 0);
      final reports = await database.reversalFailureReportDao.getForTask(
        taskId,
      );
      expect(reports, hasLength(1));
      final report = reports.single;
      expect(report.conversationId, 'conversation-1');
      expect(report.domain, 'notes');
      expect(report.action, 'update');
      expect(report.targetId, 'note-1');
      expect(report.outcome, 'failed');
      expect(report.reasonCode, 'state_conflict');
      expect(report.safeMessage, 'The note changed after the task.');
      expect(report.resolvedAt, isNull);
    },
  );

  test(
    'a second pass keeps a preserved failed entry and its single report',
    () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'entry-1', taskId: taskId));
      final handler = RecordingReversalHandler(
        'notes',
        result: const ReversalResult.failed(
          reasonCode: 'state_conflict',
          safeMessage: 'The note changed after the task.',
        ),
      );
      final service = serviceWith([handler]);

      await service.reverseTaskActions(taskId: taskId);
      final second = await service.reverseTaskActions(taskId: taskId);

      expect(await journal.findById('entry-1'), isNotNull);
      expect(handler.reversedEntries, hasLength(1));
      expect(
        await database.reversalFailureReportDao.getForTask(taskId),
        hasLength(1),
      );
      expect(second.failed, 0);
      expect(second.unresolved, 1);
    },
  );

  test('an unresolved failed entry blocks task deletion until recovery resolves it', () async {
    final journal = database.domainActionJournalDao;
    await journal.insertEntry(journalEntry(id: 'entry-1', taskId: taskId));
    await serviceWith([
      RecordingReversalHandler(
        'notes',
        result: const ReversalResult.failed(
          reasonCode: 'state_conflict',
          safeMessage: 'The note changed after the task.',
        ),
      ),
    ]).reverseTaskActions(taskId: taskId);

    expect(await journal.hasBlockingEntries(taskId), isTrue);
    await expectLater(
      database.agentTaskDao.deleteTask(taskId),
      throwsA(
        predicate(
          (error) => error.toString().toUpperCase().contains('FOREIGN KEY'),
        ),
      ),
    );

    // Simulated T13 resolution: resolve the report, then resolve and delete
    // the preserved journal entry.
    final report = (await database.reversalFailureReportDao.getForTask(taskId))
        .single;
    await database.reversalFailureReportDao.markResolved(
      report.id,
      DateTime.utc(2026, 1, 3),
    );
    await journal.updateStatus(
      'entry-1',
      status: JournalEntryStatus.failed,
      resolvedAt: DateTime.utc(2026, 1, 3),
    );
    expect(await journal.deleteEntry('entry-1'), 1);
    expect(await database.agentTaskDao.deleteTask(taskId), 1);
  });

  test(
    'a missing handler is reported as skipped and the entry is deleted',
    () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(id: 'entry-1', taskId: taskId, domain: 'calendar'),
      );

      final summary = await serviceWith([RecordingReversalHandler('notes')])
          .reverseTaskActions(taskId: taskId);

      expect(await journal.getForTask(taskId), isEmpty);
      expect(summary.skipped, 1);
      expect(summary.unresolved, 0);
      final report = (await database.reversalFailureReportDao.getForTask(
        taskId,
      )).single;
      expect(report.outcome, 'skipped');
      expect(report.reasonCode, 'handler_unavailable');
      expect(report.safeMessage, isNotEmpty);
    },
  );

  test(
    'a previously failed entry is preserved and not reported again',
    () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'entry-1',
          taskId: taskId,
          status: JournalEntryStatus.failed,
          attempts: 1,
          resolvedAt: DateTime.utc(2026, 1, 2),
        ),
      );

      final summary = await serviceWith([RecordingReversalHandler('notes')])
          .reverseTaskActions(taskId: taskId);

      expect(await journal.findById('entry-1'), isNotNull);
      expect(
        await database.reversalFailureReportDao.getForTask(taskId),
        isEmpty,
      );
      expect(summary.failed, 0);
      expect(summary.unresolved, 1);
    },
  );

  group('safety and failure handling', () {
    test('a reversing entry is never retried or handed to a handler', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'reversing',
          taskId: taskId,
          status: JournalEntryStatus.reversing,
          attempts: 1,
        ),
      );
      final handler = RecordingReversalHandler('notes');

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: taskId);

      expect(handler.reversedEntries, isEmpty);
      expect(await journal.findById('reversing'), isNotNull);
      expect(summary.unresolved, 1);
      expect(summary.reversed, 0);
    });

    test('a second pass never calls a handler twice', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'entry', taskId: taskId));
      final handler = RecordingReversalHandler('notes');
      final service = serviceWith([handler]);

      await service.reverseTaskActions(taskId: taskId);
      await service.reverseTaskActions(taskId: taskId);

      expect(handler.reversedEntries, hasLength(1));
    });

    test('a failed claim never calls a handler', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'entry', taskId: taskId));
      final handler = RecordingReversalHandler('notes');
      final service = JournalReversalService(
        journal: _LosingClaimJournalDao(database),
        reports: database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry([handler]),
      );

      final summary = await service.reverseTaskActions(taskId: taskId);

      expect(handler.reversedEntries, isEmpty);
      expect(await journal.findById('entry'), isNotNull);
      expect(summary.unresolved, 1);
    });

    test('a claim error does not stop later entries', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'a-older', taskId: taskId));
      await journal.insertEntry(journalEntry(id: 'b-newest', taskId: taskId));
      final handler = RecordingReversalHandler('notes');
      final service = JournalReversalService(
        journal: _ThrowingClaimJournalDao(database, failingId: 'b-newest'),
        reports: database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry([handler]),
      );

      final summary = await service.reverseTaskActions(taskId: taskId);

      expect(handler.reversedEntries.map((entry) => entry.id), ['a-older']);
      expect(summary.reversed, 1);
      expect(summary.unresolved, 1);
    });

    test('leaves an earlier failed entry for recovery', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'entry',
          taskId: taskId,
          status: JournalEntryStatus.failed,
          attempts: 1,
        ),
      );

      final summary = await serviceWith([RecordingReversalHandler('notes')])
          .reverseTaskActions(taskId: taskId);

      expect(await journal.findById('entry'), isNotNull);
      expect(summary.failed, 0);
      expect(summary.unresolved, 1);
    });

    test('one failed entry does not prevent other safe reversals', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(id: 'newest', taskId: taskId, domain: 'calendar'),
      );
      await journal.insertEntry(
        journalEntry(id: 'older', taskId: taskId, domain: 'notes'),
      );
      final failing = RecordingReversalHandler(
        'calendar',
        error: StateError('RAW_SECRET_HANDLER'),
      );
      final succeeding = RecordingReversalHandler('notes');

      final summary = await serviceWith([failing, succeeding])
          .reverseTaskActions(taskId: taskId);

      expect(succeeding.reversedEntries, hasLength(1));
      final remaining = await journal.getForTask(taskId);
      expect(remaining.single.id, 'newest');
      expect(remaining.single.status, JournalEntryStatus.failed);
      expect(summary.reversed, 1);
      expect(summary.failed, 1);
      expect(summary.unresolved, 0);
      final report = (await database.reversalFailureReportDao.getForTask(
        taskId,
      )).single;
      expect(report.reasonCode, 'handler_error');
      expect(report.safeMessage, isNot(contains('RAW_SECRET_HANDLER')));
    });

    test(
      'a failed report insert rolls back and leaves the entry reversing',
      () async {
        final journal = database.domainActionJournalDao;
        await journal.insertEntry(journalEntry(id: 'entry', taskId: taskId));
        final service = JournalReversalService(
          journal: journal,
          reports: _ThrowingReportDao(database),
          handlers: ReversalHandlerRegistry([
            RecordingReversalHandler(
              'notes',
              result: const ReversalResult.failed(
                reasonCode: 'state_conflict',
                safeMessage: 'The note changed after the task.',
              ),
            ),
          ]),
        );

        final summary = await service.reverseTaskActions(taskId: taskId);

        final stored = await journal.findById('entry');
        expect(stored, isNotNull);
        expect(stored!.status, JournalEntryStatus.reversing);
        expect(
          await database.reversalFailureReportDao.getForTask(taskId),
          isEmpty,
        );
        expect(summary.unresolved, 1);
      },
    );

    test(
      'a failed journal deletion for a skipped entry rolls back the report',
      () async {
        final journal = database.domainActionJournalDao;
        await journal.insertEntry(journalEntry(id: 'entry', taskId: taskId));
        final service = JournalReversalService(
          journal: _NonDeletingJournalDao(database),
          reports: database.reversalFailureReportDao,
          handlers: ReversalHandlerRegistry([
            RecordingReversalHandler(
              'notes',
              result: const ReversalResult.skipped(
                reasonCode: 'already_gone',
                safeMessage: 'The note was already removed.',
              ),
            ),
          ]),
        );

        final summary = await service.reverseTaskActions(taskId: taskId);

        expect(
          await database.reversalFailureReportDao.getForTask(taskId),
          isEmpty,
        );
        final stored = await journal.findById('entry');
        expect(stored!.status, JournalEntryStatus.reversing);
        expect(summary.unresolved, 1);
      },
    );

    test('never touches another task\'s entries or reports', () async {
      final otherTask = await AgentTaskRepository(database.agentTaskDao)
          .create(userRequest: 'Other task', workspaceId: workspaceId);
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'mine', taskId: taskId));
      await journal.insertEntry(
        journalEntry(id: 'other', taskId: otherTask.id),
      );
      final handler = RecordingReversalHandler('notes');

      await serviceWith([handler]).reverseTaskActions(taskId: taskId);

      expect(handler.reversedEntries.map((entry) => entry.id), ['mine']);
      expect(await journal.findById('other'), isNotNull);
      expect(
        await database.reversalFailureReportDao.getForTask(otherTask.id),
        isEmpty,
      );
    });

    test('a skipped result is reported and the entry is deleted', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'entry', taskId: taskId));
      final handler = RecordingReversalHandler(
        'notes',
        result: const ReversalResult.skipped(
          reasonCode: 'already_gone',
          safeMessage: 'The note was already removed.',
        ),
      );

      final summary = await serviceWith([handler])
          .reverseTaskActions(taskId: taskId);

      expect(await journal.getForTask(taskId), isEmpty);
      expect(summary.skipped, 1);
      final report = (await database.reversalFailureReportDao.getForTask(
        taskId,
      )).single;
      expect(report.outcome, 'skipped');
      expect(report.reasonCode, 'already_gone');
    });

    test('summary counters are bounded by the entries processed', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(id: 'a-reversed', taskId: taskId, domain: 'notes'),
      );
      await journal.insertEntry(
        journalEntry(id: 'b-skipped', taskId: taskId, domain: 'calendar'),
      );
      await journal.insertEntry(
        journalEntry(id: 'c-failed', taskId: taskId, domain: 'files'),
      );
      await journal.insertEntry(
        journalEntry(
          id: 'd-reversing',
          taskId: taskId,
          domain: 'mail',
          status: JournalEntryStatus.reversing,
          attempts: 1,
        ),
      );

      final summary = await serviceWith([
        RecordingReversalHandler('notes'),
        RecordingReversalHandler(
          'files',
          result: const ReversalResult.failed(
            reasonCode: 'write_failed',
            safeMessage: 'The file could not be restored.',
          ),
        ),
      ]).reverseTaskActions(taskId: taskId);

      expect(summary.reversed, 1);
      expect(summary.skipped, 1);
      expect(summary.failed, 1);
      expect(summary.unresolved, 1);
      final total =
          summary.reversed +
          summary.skipped +
          summary.failed +
          summary.unresolved;
      expect(total, 4);
    });
  });

  group('recoverTaskActions', () {
    test(
      'retries a preserved failed entry and deletes it when reversed',
      () async {
        final journal = database.domainActionJournalDao;
        await journal.insertEntry(
          journalEntry(
            id: 'entry-1',
            taskId: taskId,
            status: JournalEntryStatus.failed,
            attempts: 1,
          ),
        );
        final handler = RecordingReversalHandler('notes');

        final summary = await serviceWith([handler])
            .recoverTaskActions(taskId: taskId);

        expect(handler.reversedEntries.map((entry) => entry.id), ['entry-1']);
        expect(await journal.findById('entry-1'), isNull);
        expect(summary.reversed, 1);
        expect(summary.unresolved, 0);
      },
    );

    test('retries an interrupted reversing entry', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'entry-1',
          taskId: taskId,
          status: JournalEntryStatus.reversing,
          attempts: 2,
        ),
      );
      final handler = RecordingReversalHandler('notes');

      final summary = await serviceWith([handler])
          .recoverTaskActions(taskId: taskId);

      expect(handler.reversedEntries, hasLength(1));
      expect(await journal.findById('entry-1'), isNull);
      expect(summary.reversed, 1);
    });

    test('never touches pending or skipped entries', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(journalEntry(id: 'pending', taskId: taskId));
      await journal.insertEntry(
        journalEntry(
          id: 'skipped',
          taskId: taskId,
          status: JournalEntryStatus.skipped,
          resolvedAt: DateTime.utc(2026, 1, 2),
        ),
      );
      final handler = RecordingReversalHandler('notes');

      final summary = await serviceWith([handler])
          .recoverTaskActions(taskId: taskId);

      expect(handler.reversedEntries, isEmpty);
      expect(await journal.findById('pending'), isNotNull);
      expect(await journal.findById('skipped'), isNotNull);
      expect(summary.unresolved, 0);
      expect(summary.reversed, 0);
    });

    test(
      'keeps a failed entry with a new report when the retry fails',
      () async {
        final journal = database.domainActionJournalDao;
        await journal.insertEntry(
          journalEntry(
            id: 'entry-1',
            taskId: taskId,
            status: JournalEntryStatus.failed,
            attempts: 1,
          ),
        );
        final handler = RecordingReversalHandler(
          'notes',
          result: const ReversalResult.failed(
            reasonCode: 'state_conflict',
            safeMessage: 'The note changed after the task.',
          ),
        );

        final summary = await serviceWith([handler])
            .recoverTaskActions(taskId: taskId);

        final kept = await journal.findById('entry-1');
        expect(kept, isNotNull);
        expect(kept!.status, JournalEntryStatus.failed);
        expect(kept.attempts, 2);
        expect(summary.failed, 1);
        final reports = await database.reversalFailureReportDao.getForTask(
          taskId,
        );
        expect(reports, hasLength(1));
        expect(reports.single.reasonCode, 'state_conflict');
      },
    );

    test('a losing recovery claim never calls a handler', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'entry-1',
          taskId: taskId,
          status: JournalEntryStatus.failed,
          attempts: 1,
        ),
      );
      final handler = RecordingReversalHandler('notes');
      final service = JournalReversalService(
        journal: _LosingRecoveryClaimJournalDao(database),
        reports: database.reversalFailureReportDao,
        handlers: ReversalHandlerRegistry([handler]),
      );

      final summary = await service.recoverTaskActions(taskId: taskId);

      expect(handler.reversedEntries, isEmpty);
      expect(await journal.findById('entry-1'), isNotNull);
      expect(summary.unresolved, 1);
    });

    test('a handler error keeps the entry failed with a report', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'entry-1',
          taskId: taskId,
          status: JournalEntryStatus.failed,
          attempts: 1,
        ),
      );
      final handler = RecordingReversalHandler(
        'notes',
        error: StateError('boom'),
      );

      final summary = await serviceWith([handler])
          .recoverTaskActions(taskId: taskId);

      final kept = await journal.findById('entry-1');
      expect(kept!.status, JournalEntryStatus.failed);
      expect(summary.failed, 1);
      final report = (await database.reversalFailureReportDao.getForTask(
        taskId,
      )).single;
      expect(report.reasonCode, 'handler_error');
    });

    test('recovers preserved entries newest-first', () async {
      final journal = database.domainActionJournalDao;
      await journal.insertEntry(
        journalEntry(
          id: 'a',
          taskId: taskId,
          status: JournalEntryStatus.failed,
          attempts: 1,
        ),
      );
      await journal.insertEntry(
        journalEntry(
          id: 'b',
          taskId: taskId,
          status: JournalEntryStatus.reversing,
          attempts: 1,
        ),
      );
      final handler = RecordingReversalHandler('notes');

      await serviceWith([handler]).recoverTaskActions(taskId: taskId);

      expect(handler.reversedEntries.map((entry) => entry.id), ['b', 'a']);
    });
  });
}
