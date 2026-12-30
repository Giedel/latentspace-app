import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v7_downgrade.dart';
import '../../helpers/schema_v10_downgrade.dart';
import '../../helpers/schema_v6_downgrade.dart';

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

  /// Rebuilds an older schema shape on a database created at the current
  /// version, so reopening exercises the real upgrade path. This removes the
  /// schema v6, v5, and v4 additions as well as the columns introduced after
  /// [version].
  Future<void> downgradeTo(AppDatabase database, int version) async {
    await database.customStatement('PRAGMA foreign_keys = OFF');
    await downgradeSchemaV10(database);
    await downgradeSchemaV7(database);
    if (version < 6) {
      await downgradeSchemaV6(database);
    }
    if (version < 5) {
      await database.customStatement('DROP TABLE IF EXISTS notes');
    }
    await database.customStatement(
      'DROP TABLE IF EXISTS conversation_messages',
    );
    await database.customStatement('DROP TABLE IF EXISTS conversations');
    await database.customStatement(
      'ALTER TABLE agent_tasks DROP COLUMN conversation_id',
    );
    if (version < 3) {
      await database.customStatement(
        'DROP TRIGGER IF EXISTS trg_file_snapshots_creation_order',
      );
      await database.customStatement(
        'ALTER TABLE file_snapshots DROP COLUMN creation_order',
      );
    }
    if (version < 2) {
      await database.customStatement(
        'ALTER TABLE file_snapshots DROP COLUMN kind',
      );
    }
    await database.customStatement('PRAGMA user_version = $version');
    await database.customStatement('PRAGMA foreign_keys = ON');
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

  test('upgrades a schema version 1 database to the current schema', () async {
    final versionOne = openDatabase();
    final workspace = await WorkspaceRepository(versionOne.workspaceDao)
        .add(name: 'Workspace', rootUri: 'content://tree/workspace');
    final task = await AgentTaskRepository(versionOne.agentTaskDao)
        .create(userRequest: 'Migration test', workspaceId: workspace.id);
    await versionOne.fileSnapshotDao.insertSnapshot(
      FileSnapshotsCompanion.insert(
        id: 'legacy-snapshot',
        taskId: task.id,
        originalPath: 'notes/a.txt',
        snapshotPath: '/tmp/legacy-snapshot-bytes',
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    );

    // Rebuild the exact schema version 1 shape.
    await downgradeTo(versionOne, 1);
    await closeDatabase(versionOne);

    // Reopening runs the registered version 1 to version 5 migration.
    final upgraded = openDatabase();

    final migrated = await upgraded.fileSnapshotDao.findById('legacy-snapshot');
    expect(migrated, isNotNull);
    expect(migrated!.kind, 'file');
    expect(migrated.creationOrder, 1);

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
    expect(inserted?.creationOrder, 2);

    expect(await upgraded.fileSnapshotDao.getForTask(task.id), hasLength(2));
    expect(
      await upgraded.fileSnapshotDao.getUnrestoredForTask(task.id),
      hasLength(2),
    );

    final userVersion = await upgraded
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(userVersion.data['user_version'], 10);
  });

  test(
    'upgrades a schema version 2 database to the current schema and preserves '
    'creation order across VACUUM',
    () async {
      final versionTwo = openDatabase();
      final workspace = await WorkspaceRepository(versionTwo.workspaceDao)
          .add(name: 'Workspace', rootUri: 'content://tree/workspace');
      final task = await AgentTaskRepository(versionTwo.agentTaskDao).create(
        userRequest: 'v2 to v3 migration test',
        workspaceId: workspace.id,
      );

      final sameTimestamp = DateTime.utc(2026, 1, 1);
      final v2Ids = [
        'f47ac10b-58cc-4372-a567-0e02b2c3d479',
        '7a9b1c2d-3e4f-4a5b-8c9d-0e1f2a3b4c5d',
        '123e4567-e89b-12d3-a456-426614174000',
      ];
      for (final id in v2Ids) {
        await versionTwo.fileSnapshotDao.insertSnapshot(
          FileSnapshotsCompanion.insert(
            id: id,
            taskId: task.id,
            originalPath: 'doc.txt',
            snapshotPath: '/tmp/$id',
            createdAt: sameTimestamp,
          ),
        );
      }

      // Rebuild the exact schema version 2 shape.
      await downgradeTo(versionTwo, 2);
      await closeDatabase(versionTwo);

      final upgraded = openDatabase();

      final migratedList = await upgraded.fileSnapshotDao.getForTask(task.id);
      expect(migratedList.map((s) => s.id), v2Ids);
      expect(migratedList.map((s) => s.creationOrder), [1, 2, 3]);

      const postMigrationId = '00000000-0000-4000-8000-000000000001';
      await upgraded.fileSnapshotDao.insertSnapshot(
        FileSnapshotsCompanion.insert(
          id: postMigrationId,
          taskId: task.id,
          originalPath: 'doc.txt',
          snapshotPath: '/tmp/$postMigrationId',
          createdAt: sameTimestamp,
        ),
      );

      await upgraded.customStatement('VACUUM');

      final afterVacuum = await upgraded.fileSnapshotDao.getUnrestoredForTask(
        task.id,
      );
      expect(afterVacuum.map((s) => s.id), [...v2Ids, postMigrationId]);
      expect(afterVacuum.map((s) => s.creationOrder), [1, 2, 3, 4]);

      final userVersion = await upgraded
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(userVersion.data['user_version'], 10);
    },
  );
}
