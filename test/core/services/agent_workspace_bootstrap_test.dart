import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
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

  /// Expected canonical root for [base] without requiring [base] to exist.
  Future<String> expectedRootFor(Directory base) async {
    final parent = await base.parent.resolveSymbolicLinks();
    return p.join(parent, p.basename(base.path), 'snapshots');
  }

  Future<AgentWorkspaceBootstrap> buildBootstrap({
    Directory? base,
    Future<void> Function()? beforeDirectoryCreation,
    Future<void> Function()? afterDirectoryCreation,
    Future<void> Function()? beforeServicesOpen,
  }) async {
    final directory = base ?? baseDirectory;
    return AgentWorkspaceBootstrap(
      workspaceRepository: workspaceRepository,
      snapshotDao: database.fileSnapshotDao,
      journalDao: database.domainActionJournalDao,
      taskDao: database.agentTaskDao,
      baseDirectory: directory,
      expectedSnapshotRoot: await expectedRootFor(directory),
      beforeDirectoryCreation: beforeDirectoryCreation,
      afterDirectoryCreation: afterDirectoryCreation,
      beforeServicesOpen: beforeServicesOpen,
    );
  }

  test('provisions workspace and snapshot directories', () async {
    final workspace = await (await buildBootstrap()).ensureWorkspace();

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
    final bootstrap = await buildBootstrap();
    final first = await bootstrap.ensureWorkspace();
    final second = await bootstrap.ensureWorkspace();

    expect(second.workspaceId, first.workspaceId);
    expect(second.rootPath, first.rootPath);
    expect(await workspaceRepository.getAll(), hasLength(1));
  });

  test('two concurrent provisioning requests share one workspace', () async {
    final bootstrap = await buildBootstrap();
    final results = await Future.wait([
      bootstrap.ensureWorkspace(),
      bootstrap.ensureWorkspace(),
    ]);

    expect(results[0].workspaceId, results[1].workspaceId);
    expect(await workspaceRepository.getAll(), hasLength(1));
  });

  test('creates a missing workspace parent normally', () async {
    final nested = Directory(p.join(baseDirectory.path, 'nested'))
      ..createSync();
    final base = Directory(p.join(nested.path, 'agent_workspace'));

    final workspace = await (await buildBootstrap(base: base)).ensureWorkspace();

    expect(workspace.workspaceId, isNotEmpty);
    expect(Directory(p.join(base.path, 'workspace')).existsSync(), isTrue);
    expect(Directory(p.join(base.path, 'snapshots')).existsSync(), isTrue);
  });

  test('refuses a symlinked parent and creates nothing through it', () async {
    final target = Directory(p.join(baseDirectory.path, 'target'))
      ..createSync();
    final linked = Directory(p.join(baseDirectory.path, 'linked_workspace'));
    try {
      Link(linked.path).createSync(target.path);
    } on FileSystemException {
      return;
    }

    await expectLater(
      (await buildBootstrap(base: linked)).ensureWorkspace(),
      throwsA(isA<SnapshotStorageException>()),
    );
    expect(Directory(p.join(target.path, 'workspace')).existsSync(), isFalse);
    expect(Directory(p.join(target.path, 'snapshots')).existsSync(), isFalse);
  });

  test('rejects an expected root that does not match the parent', () async {
    final bootstrap = AgentWorkspaceBootstrap(
      workspaceRepository: workspaceRepository,
      snapshotDao: database.fileSnapshotDao,
      journalDao: database.domainActionJournalDao,
      taskDao: database.agentTaskDao,
      baseDirectory: baseDirectory,
      expectedSnapshotRoot: p.join(
        baseDirectory.path,
        'other',
        'snapshots',
      ),
    );

    await expectLater(
      bootstrap.ensureWorkspace(),
      throwsA(isA<SnapshotStorageException>()),
    );
  });

  group('parent replacement races', () {
    test('detects a parent swapped before directory creation', () async {
      final approved = Directory(p.join(baseDirectory.path, 'approved'))
        ..createSync();
      final target = Directory(p.join(baseDirectory.path, 'target'))
        ..createSync();
      final bootstrap = await buildBootstrap(
        base: approved,
        beforeDirectoryCreation: () async {
          await approved.rename(p.join(baseDirectory.path, 'approved-old'));
          Link(approved.path).createSync(target.path);
        },
      );

      await expectLater(
        bootstrap.ensureWorkspace(),
        throwsA(isA<SnapshotStorageException>()),
      );

      expect(await workspaceRepository.getAll(), isEmpty);
      for (final name in ['workspace', 'snapshots']) {
        final outsideDir = Directory(p.join(target.path, name));
        if (outsideDir.existsSync()) {
          // Known limitation: empty directories may have been created outside.
          expect(outsideDir.listSync(), isEmpty);
        }
      }
    });

    test('detects a parent swapped after directory creation', () async {
      final approved = Directory(p.join(baseDirectory.path, 'approved'))
        ..createSync();
      final target = Directory(p.join(baseDirectory.path, 'target'))
        ..createSync();
      final bootstrap = await buildBootstrap(
        base: approved,
        afterDirectoryCreation: () async {
          await approved.rename(p.join(baseDirectory.path, 'approved-old'));
          Link(approved.path).createSync(target.path);
        },
      );

      await expectLater(
        bootstrap.ensureWorkspace(),
        throwsA(isA<SnapshotStorageException>()),
      );

      expect(await workspaceRepository.getAll(), isEmpty);
      expect(Directory(p.join(target.path, 'workspace')).existsSync(), isFalse);
      expect(Directory(p.join(target.path, 'snapshots')).existsSync(), isFalse);
    });

    test('does not insert a workspace row when storage fails', () async {
      final target = Directory(p.join(baseDirectory.path, 'target'))
        ..createSync();
      final bootstrap = await buildBootstrap(
        beforeServicesOpen: () async {
          final snapshots = Directory(p.join(baseDirectory.path, 'snapshots'));
          if (snapshots.existsSync()) await snapshots.delete(recursive: true);
          Link(snapshots.path).createSync(target.path);
        },
      );

      await expectLater(
        bootstrap.ensureWorkspace(),
        throwsA(isA<SnapshotStorageException>()),
      );
      expect(await workspaceRepository.getAll(), isEmpty);
    });
  });

  test(
    'rejects a symlinked workspace directory before creating snapshots',
    () async {
      final target = Directory(p.join(baseDirectory.path, 'target'))
        ..createSync();
      final workspace = Directory(p.join(baseDirectory.path, 'workspace'));
      Link(workspace.path).createSync(target.path);

      await expectLater(
        (await buildBootstrap()).ensureWorkspace(),
        throwsA(isA<SnapshotStorageException>()),
      );
      expect(await workspaceRepository.getAll(), isEmpty);
      expect(
        Directory(p.join(baseDirectory.path, 'snapshots')).existsSync(),
        isFalse,
      );
    },
  );

  test(
    'rejects a symlinked snapshot root before creating the workspace',
    () async {
      final target = Directory(p.join(baseDirectory.path, 'target'))
        ..createSync();
      final snapshots = Directory(p.join(baseDirectory.path, 'snapshots'));
      Link(snapshots.path).createSync(target.path);

      await expectLater(
        (await buildBootstrap()).ensureWorkspace(),
        throwsA(isA<SnapshotStorageException>()),
      );
      expect(await workspaceRepository.getAll(), isEmpty);
      expect(
        Directory(p.join(baseDirectory.path, 'workspace')).existsSync(),
        isFalse,
      );
    },
  );

  test('rejects a file at the workspace path', () async {
    final file = File(p.join(baseDirectory.path, 'workspace'))
      ..writeAsStringSync('x');

    await expectLater(
      (await buildBootstrap()).ensureWorkspace(),
      throwsA(isA<SnapshotStorageException>()),
    );
    expect(await file.readAsString(), 'x');
    expect(
      Directory(p.join(baseDirectory.path, 'snapshots')).existsSync(),
      isFalse,
    );
  });

  test('rejects a file at the snapshot path', () async {
    final file = File(p.join(baseDirectory.path, 'snapshots'))
      ..writeAsStringSync('x');

    await expectLater(
      (await buildBootstrap()).ensureWorkspace(),
      throwsA(isA<SnapshotStorageException>()),
    );
    expect(await file.readAsString(), 'x');
    expect(
      Directory(p.join(baseDirectory.path, 'workspace')).existsSync(),
      isFalse,
    );
  });

  test('genuine database failures are not swallowed', () async {    final bootstrap = AgentWorkspaceBootstrap(
      workspaceRepository: _FailingWorkspaceRepository(database.workspaceDao),
      snapshotDao: database.fileSnapshotDao,
      journalDao: database.domainActionJournalDao,
      taskDao: database.agentTaskDao,
      baseDirectory: baseDirectory,
      expectedSnapshotRoot: await expectedRootFor(baseDirectory),
    );

    await expectLater(bootstrap.ensureWorkspace(), throwsA(isA<StateError>()));
  });
}
