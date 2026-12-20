import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/services/agent_workspace_bootstrap.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_database.dart';

class _FailingWorkspaceRepository extends WorkspaceRepository {
  _FailingWorkspaceRepository(super.dao);

  @override
  Future<Workspace> add({required String name, required String rootUri}) {
    throw StateError('disk unavailable');
  }
}

void main() {
  late AppDatabase database;
  late Directory baseDirectory;
  late WorkspaceRepository workspaceRepository;

  setUp(() async {
    database = createTestDatabase();
    baseDirectory = await Directory.systemTemp.createTemp(
      'latentspace_workspace_boot_',
    );
    workspaceRepository = WorkspaceRepository(database.workspaceDao);
  });

  tearDown(() async {
    await database.close();
    if (await baseDirectory.exists()) {
      await baseDirectory.delete(recursive: true);
    }
  });

  AgentWorkspaceBootstrap buildBootstrap() {
    return AgentWorkspaceBootstrap(
      workspaceRepository: workspaceRepository,
      snapshotDao: database.fileSnapshotDao,
      journalDao: database.domainActionJournalDao,
      taskDao: database.agentTaskDao,
      baseDirectory: baseDirectory,
    );
  }

  test('provisions workspace and snapshot directories', () async {
    final workspace = await buildBootstrap().ensureWorkspace();

    expect(workspace.label, AgentWorkspaceBootstrap.label);
    expect(workspace.filesystemActions.workspaceId, workspace.workspaceId);
    expect(
      await Directory(p.join(baseDirectory.path, 'workspace')).exists(),
      isTrue,
    );
    expect(
      await Directory(p.join(baseDirectory.path, 'snapshots')).exists(),
      isTrue,
    );
    final expectedRoot = await Directory(
      p.join(baseDirectory.path, 'workspace'),
    ).resolveSymbolicLinks();
    expect(workspace.rootPath, expectedRoot);

    final rows = await workspaceRepository.getAll();
    expect(rows, hasLength(1));
    expect(rows.single.id, workspace.workspaceId);
  });

  test('is idempotent and reuses the persisted workspace row', () async {
    final bootstrap = buildBootstrap();
    final first = await bootstrap.ensureWorkspace();
    final second = await bootstrap.ensureWorkspace();

    expect(second.workspaceId, first.workspaceId);
    expect(second.rootPath, first.rootPath);
    expect(await workspaceRepository.getAll(), hasLength(1));
  });

  test('two concurrent provisioning requests share one workspace', () async {
    final bootstrap = buildBootstrap();
    final results = await Future.wait([
      bootstrap.ensureWorkspace(),
      bootstrap.ensureWorkspace(),
    ]);

    expect(results[0].workspaceId, results[1].workspaceId);
    expect(await workspaceRepository.getAll(), hasLength(1));
  });

  test('genuine database failures are not swallowed', () async {
    final bootstrap = AgentWorkspaceBootstrap(
      workspaceRepository: _FailingWorkspaceRepository(database.workspaceDao),
      snapshotDao: database.fileSnapshotDao,
      journalDao: database.domainActionJournalDao,
      taskDao: database.agentTaskDao,
      baseDirectory: baseDirectory,
    );

    await expectLater(bootstrap.ensureWorkspace(), throwsA(isA<StateError>()));
  });
}
