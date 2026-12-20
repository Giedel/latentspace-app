import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reader.dart';
import 'package:latentspace/core/cancellation/cancellation_report_reason.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/reversal_failure_report_dao.dart';

import '../../helpers/test_database.dart';

/// Report DAO whose read always fails.
class _ThrowingReportDao extends ReversalFailureReportDao {
  _ThrowingReportDao(super.db);

  @override
  Future<List<ReversalFailureReport>> getForTask(String taskId) {
    return Future.error(StateError('simulated report read failure'));
  }
}

/// Report DAO that counts reads while delegating to the real one.
class _CountingReportDao extends ReversalFailureReportDao {
  _CountingReportDao(super.db);

  int calls = 0;

  @override
  Future<List<ReversalFailureReport>> getForTask(String taskId) {
    calls++;
    return super.getForTask(taskId);
  }
}

void main() {
  late AppDatabase database;

  setUp(() {
    database = createTestDatabase();
  });

  tearDown(() async {
    await database.close();
  });

  ReversalFailureReportsCompanion report(
    String id, {
    String taskId = 'task-1',
    String message = 'The note changed after the task, so it was kept.',
    String outcome = 'skipped',
    DateTime? resolvedAt,
    DateTime? createdAt,
  }) {
    return ReversalFailureReportsCompanion.insert(
      id: id,
      taskId: taskId,
      domain: 'notes',
      action: 'update',
      targetId: 'secret-target-id',
      outcome: outcome,
      reasonCode: 'state_changed',
      safeMessage: message,
      createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
      resolvedAt: resolvedAt == null ? const Value.absent() : Value(resolvedAt),
    );
  }

  DurableCancellationReportReader reader([ReversalFailureReportDao? dao]) {
    return DurableCancellationReportReader(
      dao ?? database.reversalFailureReportDao,
    );
  }

  test('returns only the safe reason fields for unresolved reports', () async {
    await database.reversalFailureReportDao.insertReport(report('r1'));

    final reasons = await reader().readForTask('task-1');

    expect(reasons, hasLength(1));
    expect(reasons.single.outcome, CancellationReportReasonOutcome.skipped);
    expect(
      reasons.single.message,
      'The note changed after the task, so it was kept.',
    );
  });

  test('maps persisted outcomes to bounded reason outcomes', () async {
    await database.reversalFailureReportDao.insertReport(
      report(
        'failed',
        outcome: 'failed',
        createdAt: DateTime.utc(2026, 1, 1, 1),
      ),
    );
    await database.reversalFailureReportDao.insertReport(
      report(
        'skipped',
        outcome: 'skipped',
        message: 'The note action was already undone.',
        createdAt: DateTime.utc(2026, 1, 1, 2),
      ),
    );
    await database.reversalFailureReportDao.insertReport(
      report(
        'unknown',
        outcome: 'unresolved',
        message: 'No reversal handler could undo this action.',
        createdAt: DateTime.utc(2026, 1, 1, 3),
      ),
    );

    final reasons = await reader().readForTask('task-1');

    expect(reasons.map((reason) => reason.outcome), [
      CancellationReportReasonOutcome.other,
      CancellationReportReasonOutcome.skipped,
      CancellationReportReasonOutcome.failed,
    ]);
  });

  test('drops resolved reports', () async {
    await database.reversalFailureReportDao.insertReport(
      report('resolved', resolvedAt: DateTime.utc(2026, 1, 2)),
    );
    await database.reversalFailureReportDao.insertReport(report('open'));

    final reasons = await reader().readForTask('task-1');

    expect(reasons, hasLength(1));
    expect(
      reasons.single.message,
      'The note changed after the task, so it was kept.',
    );
  });

  test('approves only the messages current handlers can persist', () {
    for (final message in DurableCancellationReportReader.approvedMessages) {
      expect(
        DurableCancellationReportReader.isApprovedMessage(message),
        isTrue,
        reason: message,
      );
    }

    expect(
      DurableCancellationReportReader.isApprovedMessage(
        'Deleted note /home/user/secret.txt with content: buy milk',
      ),
      isFalse,
    );
    expect(DurableCancellationReportReader.isApprovedMessage(''), isFalse);
  });

  test('replaces unapproved messages with the safe fallback', () async {
    await database.reversalFailureReportDao.insertReport(
      report(
        'r1',
        message: 'Deleted note /home/user/secret.txt with content: buy milk',
      ),
    );

    final reasons = await reader().readForTask('task-1');

    expect(
      reasons.single.message,
      DurableCancellationReportReader.fallbackMessage,
    );
    expect(reasons.single.message, isNot(contains('secret')));
    expect(reasons.single.message, isNot(contains('/home')));
  });

  test('keeps current filesystem handler messages unchanged', () async {
    const messages = [
      'The recorded filesystem state was invalid.',
      'The saved file backup did not match the recorded action.',
      'The saved file backup could not be read.',
    ];
    for (var index = 0; index < messages.length; index++) {
      await database.reversalFailureReportDao.insertReport(
        report(
          'fs$index',
          message: messages[index],
          createdAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: index)),
        ),
      );
    }

    final reasons = await reader().readForTask('task-1');

    expect(reasons.map((reason) => reason.message), messages.reversed);
  });

  test('normalizes whitespace before checking the allowlist', () async {
    await database.reversalFailureReportDao.insertReport(
      report(
        'r1',
        message: '  The note changed after the task,\n\t so it was kept.  ',
      ),
    );

    final reasons = await reader().readForTask('task-1');

    expect(
      reasons.single.message,
      'The note changed after the task, so it was kept.',
    );
  });

  test('collapses duplicate messages into one reason', () async {
    await database.reversalFailureReportDao.insertReport(report('r1'));
    await database.reversalFailureReportDao.insertReport(
      report('r2', createdAt: DateTime.utc(2026, 1, 2)),
    );

    expect(await reader().readForTask('task-1'), hasLength(1));
  });

  test('caps the number of returned reasons', () async {
    final messages = DurableCancellationReportReader.approvedMessages
        .take(DurableCancellationReportReader.maxReasons + 2)
        .toList();
    for (var index = 0; index < messages.length; index++) {
      await database.reversalFailureReportDao.insertReport(
        report(
          'r$index',
          message: messages[index],
          createdAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: index)),
        ),
      );
    }

    final reasons = await reader().readForTask('task-1');

    expect(reasons, hasLength(DurableCancellationReportReader.maxReasons));
  });

  test('keeps the newest report first', () async {
    await database.reversalFailureReportDao.insertReport(
      report(
        'older',
        message: 'The note action was already undone.',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );
    await database.reversalFailureReportDao.insertReport(
      report(
        'newer',
        message: 'A file changed after the task, so it was kept.',
        createdAt: DateTime.utc(2026, 1, 2),
      ),
    );

    final reasons = await reader().readForTask('task-1');

    expect(reasons.map((reason) => reason.message), [
      'A file changed after the task, so it was kept.',
      'The note action was already undone.',
    ]);
  });

  test('does not query for an empty task id', () async {
    final dao = _CountingReportDao(database);

    expect(await reader(dao).readForTask('   '), isEmpty);
    expect(dao.calls, 0);
  });

  test('returns no reasons when the query fails', () async {
    expect(
      await reader(_ThrowingReportDao(database)).readForTask('task-1'),
      isEmpty,
    );
  });
}
