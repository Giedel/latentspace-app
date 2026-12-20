import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/domain_action_journal_dao.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:latentspace/core/filesystem/file_snapshot_service.dart';
import 'package:latentspace/core/filesystem/filesystem_action_journal.dart';
import 'package:latentspace/core/filesystem/filesystem_action_state.dart';
import 'package:latentspace/core/filesystem/fnv1a_checksum.dart';
import 'package:latentspace/core/filesystem/snapshot_storage.dart';
import 'package:latentspace/core/filesystem/temp_directory_file_system.dart';

import '../../helpers/test_database.dart';

class _ThrowingJournalDao extends DomainActionJournalDao {
  _ThrowingJournalDao(super.db);

  @override
  Future<void> insertEntry(DomainActionJournalCompanion entry) async {
    throw StateError('simulated journal failure');
  }
}

void main() {
  late AppDatabase database;
  late Directory root;
  late Directory snapshotDirectory;
  late TempDirectoryFileSystem fileSystem;
  late SnapshotStorage storage;
  late FileSnapshotService snapshots;
  late FilesystemActionJournal actions;
  late String taskId;
  late String workspaceId;

  setUp(() async {
    database = createTestDatabase();
    root = await Directory.systemTemp.createTemp('latentspace_journal_root_');
    snapshotDirectory = await Directory.systemTemp.createTemp(
      'latentspace_journal_snap_',
    );
    fileSystem = await TempDirectoryFileSystem.open(root);
    storage = await DirectorySnapshotStorage.open(snapshotDirectory);
    snapshots = FileSnapshotService(
      fileSystem: fileSystem,
      storage: storage,
      dao: database.fileSnapshotDao,
    );
    final workspace = await WorkspaceRepository(database.workspaceDao).add(
      name: 'Workspace',
      rootUri: 'content://tree/workspace',
    );
    workspaceId = workspace.id;
    final task = await AgentTaskRepository(database.agentTaskDao).create(
      userRequest: 'Journal test',
      workspaceId: workspace.id,
    );
    taskId = task.id;
    actions = FilesystemActionJournal(
      fileSystem: fileSystem,
      snapshots: snapshots,
      journal: database.domainActionJournalDao,
      workspaceId: workspaceId,
    );
  });

  tearDown(() async {
    await database.close();
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
    if (await snapshotDirectory.exists()) {
      await snapshotDirectory.delete(recursive: true);
    }
  });

  Future<DomainActionJournalEntry> onlyEntry() async =>
      (await database.domainActionJournalDao.getForTask(taskId)).single;

  group('recordWrite', () {
    test('journals a created file before mutation', () async {
      final record = await actions.recordWrite(
        taskId: taskId,
        toolCallId: 'call-1',
        path: 'a.txt',
        content: 'hello',
      );

      expect(record, isNotNull);
      final entry = await onlyEntry();
      expect(entry.domain, 'filesystem');
      expect(entry.action, 'write');
      expect(entry.targetId, 'a.txt');
      expect(entry.toolCallId, 'call-1');
      expect(entry.status, 'pending');
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      expect(prior.paths.single.path, 'a.txt');
      expect(prior.paths.single.state.kind, FilesystemEntryKind.missing);
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.single.state.checksum,
        Fnv1aChecksum.ofBytes(utf8.encode('hello')),
      );
      expect(await fileSystem.exists('a.txt'), isFalse);
    });

    test('snapshots an existing file as prior state', () async {
      await fileSystem.writeText('a.txt', 'old');

      await actions.recordWrite(
        taskId: taskId,
        path: 'a.txt',
        content: 'new',
      );

      final entry = await onlyEntry();
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      final priorPath = prior.paths.single;
      expect(priorPath.state.kind, FilesystemEntryKind.file);
      expect(priorPath.snapshotId, isNotNull);
      final snapshot = await database.fileSnapshotDao.findById(
        priorPath.snapshotId!,
      );
      expect(snapshot!.taskId, taskId);
      expect(await storage.load(snapshot.snapshotPath), utf8.encode('old'));
    });

    test('records implicitly created parent directories', () async {
      await actions.recordWrite(
        taskId: taskId,
        path: 'a/b/c.txt',
        content: 'x',
        createParents: true,
      );

      final expected = FilesystemExpectedManifest.decode(
        (await onlyEntry()).expectedStateJson,
      );
      expect(
        expected.paths.map((entry) => entry.path),
        containsAll(['a', 'a/b', 'a/b/c.txt']),
      );
      expect(
        expected.paths.firstWhere((entry) => entry.path == 'a/b').state.kind,
        FilesystemEntryKind.directory,
      );
    });

    test('rejects a missing parent when createParents is false', () async {
      await expectLater(
        actions.recordWrite(
          taskId: taskId,
          path: 'a/b.txt',
          content: 'x',
        ),
        throwsA(isA<FilesystemActionException>()),
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });
  });

  group('recordEdit', () {
    test('journals prior content and the expected edited checksum', () async {
      await fileSystem.writeText('a.txt', 'original');

      await actions.recordEdit(
        taskId: taskId,
        path: 'a.txt',
        updatedContent: 'edited',
      );

      final entry = await onlyEntry();
      expect(entry.action, 'edit');
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      expect(prior.paths.single.state.kind, FilesystemEntryKind.file);
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.single.state.checksum,
        Fnv1aChecksum.ofBytes(utf8.encode('edited')),
      );
    });

    test('rejects a missing file', () async {
      await expectLater(
        actions.recordEdit(
          taskId: taskId,
          path: 'missing.txt',
          updatedContent: 'x',
        ),
        throwsA(isA<Exception>()),
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });
  });

  group('recordMove', () {
    test('journals both sides of a file move', () async {
      await fileSystem.writeText('source.txt', 'content');

      await actions.recordMove(
        taskId: taskId,
        source: 'source.txt',
        destination: 'dest.txt',
        overwrite: false,
        createParents: false,
      );

      final entry = await onlyEntry();
      expect(entry.action, 'move');
      expect(entry.targetId, 'source.txt');
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        prior.paths.map((path) => path.path),
        containsAll(['source.txt', 'dest.txt']),
      );
      expect(
        expected.paths
            .firstWhere((path) => path.path == 'source.txt')
            .state
            .kind,
        FilesystemEntryKind.missing,
      );
      final sourceChecksum = prior.paths
          .firstWhere((path) => path.path == 'source.txt')
          .state
          .checksum;
      expect(
        expected.paths
            .firstWhere((path) => path.path == 'dest.txt')
            .state
            .checksum,
        sourceChecksum,
      );
    });

    test('journals every entry of a moved directory tree', () async {
      await fileSystem.writeText('tree/a.txt', 'a', createParents: true);
      await fileSystem.writeText('tree/sub/b.txt', 'b', createParents: true);

      await actions.recordMove(
        taskId: taskId,
        source: 'tree',
        destination: 'moved',
        overwrite: false,
        createParents: false,
      );

      final entry = await onlyEntry();
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        prior.paths.map((path) => path.path),
        containsAll(['tree', 'tree/a.txt', 'tree/sub', 'tree/sub/b.txt']),
      );
      expect(
        expected.paths.map((path) => path.path),
        containsAll([
          'tree',
          'tree/a.txt',
          'tree/sub',
          'tree/sub/b.txt',
          'moved',
          'moved/a.txt',
          'moved/sub',
          'moved/sub/b.txt',
        ]),
      );
    });

    test('refuses an existing directory destination', () async {
      await fileSystem.writeText('source.txt', 'x');
      await fileSystem.createDirectory('dest');

      await expectLater(
        actions.recordMove(
          taskId: taskId,
          source: 'source.txt',
          destination: 'dest',
          overwrite: true,
          createParents: false,
        ),
        throwsA(isA<FilesystemActionException>()),
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });

    test('refuses to move a directory inside itself', () async {
      await fileSystem.createDirectory('tree');

      await expectLater(
        actions.recordMove(
          taskId: taskId,
          source: 'tree',
          destination: 'tree/inner',
          overwrite: false,
          createParents: true,
        ),
        throwsA(isA<FilesystemActionException>()),
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });
  });

  group('recordCopy', () {
    test('journals the destination expected state', () async {
      await fileSystem.writeText('source.txt', 'content');
      await fileSystem.writeText('dest.txt', 'old');

      await actions.recordCopy(
        taskId: taskId,
        source: 'source.txt',
        destination: 'dest.txt',
        overwrite: true,
        createParents: false,
      );

      final entry = await onlyEntry();
      expect(entry.action, 'copy');
      expect(entry.targetId, 'dest.txt');
      final prior = FilesystemPriorManifest.decode(entry.priorStateJson!);
      expect(
        prior.paths
            .firstWhere((path) => path.path == 'dest.txt')
            .state
            .kind,
        FilesystemEntryKind.file,
      );
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.single.state.checksum,
        Fnv1aChecksum.ofBytes(utf8.encode('content')),
      );
    });

    test('refuses a source above the byte limit', () async {
      await fileSystem.writeText('big.txt', 'x' * 64);
      final limited = FilesystemActionJournal(
        fileSystem: fileSystem,
        snapshots: snapshots,
        journal: database.domainActionJournalDao,
        workspaceId: workspaceId,
        maxBytes: 8,
      );

      await expectLater(
        limited.recordCopy(
          taskId: taskId,
          source: 'big.txt',
          destination: 'copy.txt',
          overwrite: false,
          createParents: false,
        ),
        throwsA(isA<Exception>()),
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });
  });

  group('recordDelete', () {
    test('refuses the workspace root', () async {
      await expectLater(
        actions.recordDelete(taskId: taskId, path: '.', recursive: true),
        throwsA(isA<FilesystemActionException>()),
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });

    test('journals a whole tree as deleted', () async {
      await fileSystem.writeText('tree/a.txt', 'a', createParents: true);
      await fileSystem.writeText('tree/sub/b.txt', 'b', createParents: true);

      await actions.recordDelete(
        taskId: taskId,
        path: 'tree',
        recursive: true,
      );

      final entry = await onlyEntry();
      expect(entry.action, 'delete');
      expect(entry.targetId, 'tree');
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.every(
          (path) => path.state.kind == FilesystemEntryKind.missing,
        ),
        isTrue,
      );
      expect(
        expected.paths.map((path) => path.path),
        containsAll(['tree', 'tree/a.txt', 'tree/sub', 'tree/sub/b.txt']),
      );
    });
  });

  group('recordCreateDirectory', () {
    test('returns null when the directory already exists', () async {
      await fileSystem.createDirectory('exists');

      expect(
        await actions.recordCreateDirectory(taskId: taskId, path: 'exists'),
        isNull,
      );
      expect(await database.domainActionJournalDao.getForTask(taskId), isEmpty);
    });

    test('journals the missing chain as created directories', () async {
      await actions.recordCreateDirectory(taskId: taskId, path: 'one/two');

      final entry = await onlyEntry();
      expect(entry.action, 'mkdir');
      final expected = FilesystemExpectedManifest.decode(
        entry.expectedStateJson,
      );
      expect(
        expected.paths.map((path) => path.path),
        containsAll(['one', 'one/two']),
      );
      expect(
        expected.paths.every(
          (path) => path.state.kind == FilesystemEntryKind.directory,
        ),
        isTrue,
      );
    });
  });

  group('verify', () {
    test('checks the expected state and detects a later user change', () async {
      final record = await actions.recordWrite(
        taskId: taskId,
        path: 'a.txt',
        content: 'hello',
      );

      await fileSystem.writeText('a.txt', 'hello');
      expect(await actions.verify(record), isTrue);

      await fileSystem.writeText('a.txt', 'user change');
      expect(await actions.verify(record), isFalse);
    });
  });

  group('failure handling', () {
    test('marks an unverified action as unresolved', () async {
      final record = await actions.recordWrite(
        taskId: taskId,
        path: 'a.txt',
        content: 'x',
      );

      await actions.markUnresolved(
        record,
        details: 'The write could not be verified',
      );

      final entry = await onlyEntry();
      expect(entry.status, 'failed');
      expect(entry.resolvedAt, isNull);
      expect(entry.errorDetails, 'The write could not be verified');
    });

    test('a journal failure discards captured snapshots', () async {
      await fileSystem.writeText('a.txt', 'old');
      final failing = FilesystemActionJournal(
        fileSystem: fileSystem,
        snapshots: snapshots,
        journal: _ThrowingJournalDao(database),
        workspaceId: workspaceId,
      );

      await expectLater(
        failing.recordWrite(taskId: taskId, path: 'a.txt', content: 'new'),
        throwsA(isA<StateError>()),
      );

      expect(await database.fileSnapshotDao.getForTask(taskId), isEmpty);
      expect(await snapshotDirectory.list().toList(), isEmpty);
      expect(await fileSystem.readText('a.txt'), 'old');
    });
  });
}
