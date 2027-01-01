import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reader.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/filesystem/snapshot_presence_probe.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/reversal/journal_recovery_service.dart';
import 'package:latentspace/core/reversal/recovery_assessment.dart';
import 'package:path/path.dart' as p;

import '../../helpers/reversal_test_doubles.dart';
import '../../helpers/test_database.dart';

/// Probe that always throws instead of returning a result.
class _ThrowingProbe implements SnapshotPresenceProbe {
  const _ThrowingProbe();

  @override
  Future<SnapshotPresence> check(String locator) {
    throw StateError('probe failed');
  }
}

/// Probe that records every check and returns a fixed result.
class _CountingProbe implements SnapshotPresenceProbe {
  _CountingProbe(this.result);

  final SnapshotPresence result;
  int calls = 0;

  @override
  Future<SnapshotPresence> check(String locator) async {
    calls++;
    return result;
  }
}

void main() {
  late AppDatabase database;
  late Directory snapshotRoot;
  late String canonicalSnapshotRoot;
  late AgentTaskRepository tasks;

  setUp(() async {
    database = createTestDatabase();
    snapshotRoot = await Directory.systemTemp.createTemp('recovery_snap_');
    canonicalSnapshotRoot = await snapshotRoot.resolveSymbolicLinks();
    tasks = AgentTaskRepository(database.agentTaskDao);
    addTearDown(() async {
      await database.close();
      if (await snapshotRoot.exists()) {
        await snapshotRoot.delete(recursive: true);
      }
    });
  });

  JournalRecoveryService service({
    SnapshotPresenceProbe? probe,
    CancellationReportReader? reports,
  }) {
    return JournalRecoveryService(
      journal: database.domainActionJournalDao,
      tasks: database.agentTaskDao,
      snapshots: database.fileSnapshotDao,
      reports:
          reports ??
          DurableCancellationReportReader(database.reversalFailureReportDao),
      snapshotProbe:
          probe ??
          FileSnapshotPresenceProbe(
            location: SnapshotStorageRoot(
              directory: snapshotRoot,
              canonicalPath: canonicalSnapshotRoot,
            ),
          ),
    );
  }

  Future<AgentTask> createTask({
    String? id,
    String status = AgentTaskStatus.cancelled,
  }) async {
    final task = await tasks.create(userRequest: 'Do the thing', id: id);
    if (status == AgentTaskStatus.cancelled) {
      await tasks.markCancelled(task.id);
    } else if (status == AgentTaskStatus.completed) {
      await tasks.markRunning(task.id);
      await tasks.markCompleted(task.id, goalOutcome: GoalOutcome.allConfirmed);
    } else if (status == AgentTaskStatus.running) {
      await tasks.markRunning(task.id);
    }
    return (await tasks.findById(task.id))!;
  }

  Future<FileSnapshot> addSnapshot(
    String taskId, {
    bool restored = false,
    bool createFile = true,
  }) async {
    final id = 'snapshot-${DateTime.now().microsecondsSinceEpoch}';
    final path = p.join(snapshotRoot.path, id);
    if (createFile) {
      File(path).writeAsStringSync('bytes');
    }
    await database.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: id,
        taskId: taskId,
        originalPath: 'a.txt',
        snapshotPath: path,
        createdAt: DateTime.utc(2026, 1, 1),
        restoredAt: restored
            ? Value(DateTime.utc(2026, 1, 2))
            : const Value.absent(),
      ),
    );
    return (await database.fileSnapshotDao.findById(id))!;
  }

  Future<void> addReport(
    String taskId, {
    String message = 'The note changed after the task, so it was kept.',
    DateTime? resolvedAt,
  }) {
    return database.reversalFailureReportDao.insertReport(
      ReversalFailureReportsCompanion.insert(
        id: 'report-${DateTime.now().microsecondsSinceEpoch}',
        taskId: taskId,
        domain: 'notes',
        action: 'update',
        targetId: 'secret-target-id',
        outcome: 'skipped',
        reasonCode: 'state_changed',
        safeMessage: message,
        createdAt: DateTime.utc(2026, 1, 1),
        resolvedAt: resolvedAt == null
            ? const Value.absent()
            : Value(resolvedAt),
      ),
    );
  }

  List<String> listing() {
    return snapshotRoot
        .listSync(recursive: true, followLinks: false)
        .map((entity) => entity.path)
        .toList()
      ..sort();
  }

  Future<Map<String, int>> tableCounts() async {
    const tables = [
      'agent_tasks',
      'domain_action_journal',
      'reversal_failure_reports',
      'file_snapshots',
      'conversation_messages',
      'agent_events',
      'agent_tool_calls',
    ];
    return {
      for (final table in tables)
        table:
            (await database
                        .customSelect('SELECT COUNT(*) AS c FROM $table')
                        .getSingle())
                    .data['c']
                as int,
    };
  }

  test('an empty database returns no assessments', () async {
    expect(await service().assessAll(), isEmpty);
  });

  test('groups entries by task and counts every status', () async {
    final first = await createTask();
    final second = await createTask();
    await database.domainActionJournalDao.insertEntry(
      journalEntry(
        id: 'a',
        taskId: first.id,
        status: JournalEntryStatus.pending,
      ),
    );
    await database.domainActionJournalDao.insertEntry(
      journalEntry(
        id: 'b',
        taskId: first.id,
        status: JournalEntryStatus.failed,
      ),
    );
    await database.domainActionJournalDao.insertEntry(
      journalEntry(
        id: 'c',
        taskId: second.id,
        status: JournalEntryStatus.skipped,
      ),
    );

    final assessments = await service().assessAll();

    expect(assessments, hasLength(2));
    final byTask = {for (final item in assessments) item.taskId: item};
    expect(byTask[first.id]!.pendingCount, 1);
    expect(byTask[first.id]!.failedCount, 1);
    expect(byTask[first.id]!.state, RecoveryState.blocked);
    expect(byTask[second.id]!.skippedCount, 1);
    expect(byTask[second.id]!.state, RecoveryState.complete);
  });

  test('assessment does not change database records', () async {
    final task = await createTask();
    await database.domainActionJournalDao.insertEntry(
      journalEntry(
        id: 'entry',
        taskId: task.id,
        status: JournalEntryStatus.reversing,
      ),
    );
    await addSnapshot(task.id);
    await addReport(task.id);

    final countsBefore = await tableCounts();
    final listingBefore = listing();
    final taskBefore = (await database.agentTaskDao.findById(task.id))
        .toString();
    final entriesBefore = (await database.domainActionJournalDao.getForTask(
      task.id,
    )).map((entry) => entry.toString()).toList();
    final reportsBefore = (await database.reversalFailureReportDao.getForTask(
      task.id,
    )).map((report) => report.toString()).toList();
    final snapshotsBefore = await database.fileSnapshotDao.getForTask(task.id);
    expect(snapshotsBefore, isNotEmpty);

    await service().assessAll();
    await service().assessTask(task.id);

    final snapshotsAfter = await database.fileSnapshotDao.getForTask(task.id);

    expect(await tableCounts(), countsBefore);
    expect(listing(), listingBefore);
    // Generated FileSnapshot equality compares every column, so this covers
    // inserted, deleted, and changed rows when combined with the id check.
    expect(
      snapshotsAfter.map((snapshot) => snapshot.id),
      snapshotsBefore.map((snapshot) => snapshot.id),
      reason: 'No snapshot row was inserted or deleted',
    );
    expect(snapshotsAfter, snapshotsBefore, reason: 'No snapshot row changed');
    expect(
      (await database.agentTaskDao.findById(task.id)).toString(),
      taskBefore,
    );
    expect(
      (await database.domainActionJournalDao.getForTask(task.id))
          .map((e) => e.toString()),
      entriesBefore,
    );
    expect(
      (await database.reversalFailureReportDao.getForTask(task.id))
          .map((r) => r.toString()),
      reportsBefore,
    );
  });

  test('approved messages are returned unchanged', () async {
    final task = await createTask();
    await addReport(task.id, message: 'The note action was already undone.');

    final assessment = await service().assessTask(task.id);

    expect(assessment!.safeMessages, ['The note action was already undone.']);
  });

  test('unknown messages use the fixed fallback', () async {
    final task = await createTask();
    await addReport(
      task.id,
      message: 'Deleted note /home/user/secret.txt with content: buy milk',
    );

    final assessment = await service().assessTask(task.id);

    expect(assessment!.safeMessages, [
      DurableCancellationReportReader.fallbackMessage,
    ]);
    expect(assessment.safeMessages.join(' '), isNot(contains('secret')));
    expect(assessment.safeMessages.join(' '), isNot(contains('/home')));
  });

  test('resolved reports are omitted', () async {
    final task = await createTask();
    await addReport(task.id, resolvedAt: DateTime.utc(2026, 1, 2));

    final assessment = await service().assessTask(task.id);

    expect(assessment!.safeMessages, isEmpty);
    expect(assessment.hasRecoveryData, isFalse);
  });

  test('missing and unknown snapshot results are counted separately', () async {
    final task = await createTask();
    await addSnapshot(task.id);
    await addSnapshot(task.id, createFile: false);
    await addSnapshot(task.id, createFile: false, restored: true);
    final outside = File(p.join(snapshotRoot.parent.path, 'outside'));
    outside.writeAsStringSync('x');
    await database.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: 'snapshot-outside',
        taskId: task.id,
        originalPath: 'b.txt',
        snapshotPath: outside.path,
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );

    final assessment = await service().assessTask(task.id);

    expect(assessment!.snapshotRows, 4);
    expect(assessment.unrestoredSnapshotRows, 3);
    expect(assessment.restoredSnapshotRows, 1);
    expect(assessment.missingSnapshotFiles, 1);
    expect(assessment.unknownSnapshotFiles, 1);
    expect(assessment.state, RecoveryState.complete);
    expect(assessment.needsAttention, isTrue);
  });

  test('only unrestored snapshot rows are probed', () async {
    final task = await createTask();
    await addSnapshot(task.id);
    final probe = _CountingProbe(SnapshotPresence.present);

    final assessment = await service(probe: probe).assessTask(task.id);

    expect(assessment!.unrestoredSnapshotRows, 1);
    expect(assessment.restoredSnapshotRows, 0);
    expect(probe.calls, 1);
  });

  test('restored snapshot rows are counted but never probed', () async {
    final task = await createTask();
    await addSnapshot(task.id, restored: true, createFile: false);
    final probe = _CountingProbe(SnapshotPresence.present);

    final assessment = await service(probe: probe).assessTask(task.id);

    expect(assessment!.unrestoredSnapshotRows, 0);
    expect(assessment.restoredSnapshotRows, 1);
    expect(assessment.snapshotRows, 1);
    expect(assessment.missingSnapshotFiles, 0);
    expect(assessment.unknownSnapshotFiles, 0);
    expect(probe.calls, 0);
  });

  test(
    'a cancelled task with pending, reversing, and failed entries is assessed',
    () async {
      final task = await createTask();
      for (final (id, status) in [
        ('pending', JournalEntryStatus.pending),
        ('reversing', JournalEntryStatus.reversing),
        ('failed', JournalEntryStatus.failed),
      ]) {
        await database.domainActionJournalDao.insertEntry(
          journalEntry(id: id, taskId: task.id, status: status),
        );
      }

      final assessment = await service().assessTask(task.id);

      expect(assessment!.taskStatus, AgentTaskStatus.cancelled);
      expect(assessment.pendingCount, 1);
      expect(assessment.reversingCount, 1);
      expect(assessment.failedCount, 1);
      expect(assessment.state, RecoveryState.blocked);
    },
  );

  test(
    'active and completed tasks are assessed without modification',
    () async {
      final running = await createTask(status: AgentTaskStatus.running);
      final completed = await createTask(status: AgentTaskStatus.completed);
      for (final task in [running, completed]) {
        await database.domainActionJournalDao.insertEntry(
          journalEntry(id: 'entry-${task.id}', taskId: task.id),
        );
      }

      final runningAssessment = await service().assessTask(running.id);
      final completedAssessment = await service().assessTask(completed.id);

      expect(runningAssessment!.taskStatus, AgentTaskStatus.running);
      expect(completedAssessment!.taskStatus, AgentTaskStatus.completed);
      expect(
        (await tasks.findById(running.id))!.status,
        AgentTaskStatus.running,
      );
      expect(
        (await tasks.findById(completed.id))!.status,
        AgentTaskStatus.completed,
      );
    },
  );

  test('a task without recovery data has nothing to show', () async {
    final task = await createTask();

    final assessment = await service().assessTask(task.id);

    expect(assessment!.hasRecoveryData, isFalse);
    expect(assessment.state, RecoveryState.complete);
  });

  test('an empty task id returns null', () async {
    expect(await service().assessTask('  '), isNull);
  });

  test('a throwing probe is reported as unknown, never thrown', () async {
    final task = await createTask();
    await addSnapshot(task.id);

    final assessment = await service(probe: const _ThrowingProbe())
        .assessTask(task.id);

    expect(assessment!.unknownSnapshotFiles, 1);
    expect(assessment.missingSnapshotFiles, 0);
  });
}
