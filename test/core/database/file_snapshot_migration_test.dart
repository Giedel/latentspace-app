import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late File databaseFile;
  var databases = <AppDatabase>[];

  AppDatabase openDatabase() {
    final database = AppDatabase(NativeDatabase(databaseFile));
    databases.add(database);
    return database;
  }

  Future<void> closeDatabase(AppDatabase database) async {
    await database.close();
    databases.remove(database);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('latentspace_migration_');
    databaseFile = File(p.join(directory.path, 'latentspace.sqlite'));
    databases = [];
  });

  tearDown(() async {
    for (final database in databases) {
      await database.close();
    }
    databases = [];
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test('upgrades a schema version 1 database to version 2', () async {
    final versionOne = openDatabase();
    final workspace = await WorkspaceRepository(versionOne.workspaceDao).add(
      name: 'Workspace',
      rootUri: 'content://tree/workspace',
    );
    final task = await AgentTaskRepository(versionOne.agentTaskDao).create(
      userRequest: 'Migration test',
      workspaceId: workspace.id,
    );
    await versionOne.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: 'legacy-snapshot',
        taskId: task.id,
        originalPath: 'notes/a.txt',
        snapshotPath: '/tmp/legacy-snapshot-bytes',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );

    // Rebuild the exact schema version 1 shape: file_snapshots without kind.
    await versionOne.customStatement('ALTER TABLE file_snapshots DROP COLUMN kind');
    await versionOne.customStatement('PRAGMA user_version = 1');
    await closeDatabase(versionOne);

    // Reopening runs the registered version 1 to version 2 migration.
    final upgraded = openDatabase();

    final migrated = await upgraded.fileSnapshotDao.findById('legacy-snapshot');
    expect(migrated, isNotNull);
    expect(migrated!.kind, 'file');

    await upgraded.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: 'post-migration-snapshot',
        taskId: task.id,
        kind: Value('symlink'),
        originalPath: 'link.txt',
        snapshotPath: '/tmp/post-migration-bytes',
        createdAt: DateTime.utc(2026, 1, 2),
      ),
    );
    final inserted = await upgraded.fileSnapshotDao.findById(
      'post-migration-snapshot',
    );
    expect(inserted?.kind, 'symlink');

    expect(await upgraded.fileSnapshotDao.getForTask(task.id), hasLength(2));
    expect(
      await upgraded.fileSnapshotDao.getUnrestoredForTask(task.id),
      hasLength(2),
    );

    final userVersion = await upgraded
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(userVersion.data['user_version'], 2);
  });
}
