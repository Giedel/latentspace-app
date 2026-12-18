import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late String taskId;

  setUp(() async {
    database = createTestDatabase();
    final workspace = await WorkspaceRepository(database.workspaceDao).add(
      name: 'Workspace',
      rootUri: 'content://tree/workspace',
    );
    final task = await AgentTaskRepository(database.agentTaskDao).create(
      userRequest: 'Report test',
      workspaceId: workspace.id,
    );
    taskId = task.id;
  });

  tearDown(() async {
    await database.close();
  });

  ReversalFailureReportsCompanion report(
    String id, {
    String task = '',
    DateTime? createdAt,
  }) {
    return ReversalFailureReportsCompanion.insert(
      id: id,
      taskId: task.isEmpty ? taskId : task,
      domain: 'notes',
      action: 'update',
      targetId: 'note-1',
      outcome: 'failed',
      reasonCode: 'state_conflict',
      safeMessage: 'The note changed after the task.',
      createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
    );
  }

  test('inserts and reads a report', () async {
    final dao = database.reversalFailureReportDao;
    await dao.insertReport(report('report-1'));

    final stored = await dao.findById('report-1');
    expect(stored, isNotNull);
    expect(stored!.taskId, taskId);
    expect(stored.domain, 'notes');
    expect(stored.outcome, 'failed');
    expect(stored.reasonCode, 'state_conflict');
    expect(stored.resolvedAt, isNull);
  });

  test('survives deletion of the task it references', () async {
    final dao = database.reversalFailureReportDao;
    await dao.insertReport(report('report-1'));

    expect(await database.agentTaskDao.deleteTask(taskId), 1);

    final stored = await dao.findById('report-1');
    expect(stored, isNotNull);
    expect(stored!.taskId, taskId);
  });

  test('orders recent reports newest first and filters by task', () async {
    final dao = database.reversalFailureReportDao;
    await dao.insertReport(
      report('older', createdAt: DateTime.utc(2026, 1, 1)),
    );
    await dao.insertReport(
      report('newer', createdAt: DateTime.utc(2026, 1, 2)),
    );
    await dao.insertReport(report('other-task', task: 'other-task'));

    final recent = await dao.getRecent();
    expect(recent.map((row) => row.id), ['newer', 'older', 'other-task']);

    final forTask = await dao.getForTask(taskId);
    expect(forTask.map((row) => row.id), ['newer', 'older']);
  });

  test('stores a report for a task that does not exist', () async {
    final dao = database.reversalFailureReportDao;
    await dao.insertReport(report('report-orphan', task: 'never-existed'));

    final stored = await dao.findById('report-orphan');
    expect(stored, isNotNull);
    expect(stored!.taskId, 'never-existed');
  });

  test('marks a report resolved', () async {
    final dao = database.reversalFailureReportDao;
    await dao.insertReport(report('report-1'));
    final resolvedAt = DateTime.utc(2026, 2, 1);

    await dao.markResolved('report-1', resolvedAt);

    expect(
      (await dao.findById('report-1'))!.resolvedAt!.isAtSameMomentAs(
        resolvedAt,
      ),
      isTrue,
    );
  });
}
