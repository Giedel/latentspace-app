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
      userRequest: 'Snapshot test',
      workspaceId: workspace.id,
    );
    taskId = task.id;
    await database.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: 'legacy',
        taskId: taskId,
        originalPath: 'a.txt',
        snapshotPath: '/tmp/a',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('legacy snapshots keep unknown expected state', () async {
    final row = await database.fileSnapshotDao.findById('legacy');

    expect(row, isNotNull);
    expect(row!.action, 'modify');
    expect(row.priorExisted, 1);
    expect(row.expectedExists, isNull);
    expect(row.expectedChecksum, isNull);
  });

  test('stores expected state on a planned snapshot', () async {
    await database.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: 'planned',
        taskId: taskId,
        originalPath: 'b.txt',
        snapshotPath: '/tmp/b',
        createdAt: DateTime.utc(2026, 1, 2),
      ),
    );

    final rows = await database.fileSnapshotDao.setExpectedState(
      'planned',
      action: 'create',
      priorExisted: 0,
      expectedExists: 1,
      expectedChecksum: 'abc123',
    );

    expect(rows, 1);
    final row = await database.fileSnapshotDao.findById('planned');
    expect(row!.action, 'create');
    expect(row.priorExisted, 0);
    expect(row.expectedExists, 1);
    expect(row.expectedChecksum, 'abc123');
  });
}
