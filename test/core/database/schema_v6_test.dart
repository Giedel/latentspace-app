import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/workspace_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/schema_v7_downgrade.dart';
import '../../helpers/schema_v10_downgrade.dart';
import '../../helpers/test_database.dart';

void main() {
  group('schema v6 fresh database', () {
    late AppDatabase database;

    setUp(() {
      database = createTestDatabase();
    });

    tearDown(() async {
      await database.close();
    });

    Future<Map<String, Map<String, Object?>>> columnsOf(String table) async {
      final rows = await database
          .customSelect('PRAGMA table_info($table)')
          .get();
      return {for (final row in rows) row.data['name'] as String: row.data};
    }

    test('reports schema version 6', () async {
      final version = await database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 11);
    });

    test('creates the domain action journal table', () async {
      final columns = await columnsOf('domain_action_journal');
      expect(
        columns.keys,
        containsAll([
          'id',
          'task_id',
          'tool_call_id',
          'domain',
          'action',
          'target_id',
          'prior_state_json',
          'expected_state_json',
          'status',
          'attempts',
          'creation_order',
          'created_at',
          'updated_at',
          'resolved_at',
          'error_details',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['task_id']!['notnull'], 1);
      expect(columns['expected_state_json']!['notnull'], 1);
      expect(columns['prior_state_json']!['notnull'], 0);
      expect(columns['status']!['dflt_value'], "'pending'");
    });

    test('creates the reversal failure report table', () async {
      final columns = await columnsOf('reversal_failure_reports');
      expect(
        columns.keys,
        containsAll([
          'id',
          'task_id',
          'conversation_id',
          'domain',
          'action',
          'target_id',
          'outcome',
          'reason_code',
          'safe_message',
          'created_at',
          'resolved_at',
        ]),
      );
      expect(columns['id']!['pk'], 1);
      expect(columns['task_id']!['notnull'], 1);
    });

    test('adds task message links', () async {
      final columns = await columnsOf('agent_tasks');
      expect(columns, contains('user_message_id'));
      expect(columns, contains('assistant_message_id'));
      expect(columns['user_message_id']!['notnull'], 0);
      expect(columns['assistant_message_id']!['notnull'], 0);
    });

    test('adds file snapshot expected-state fields', () async {
      final columns = await columnsOf('file_snapshots');
      expect(columns['action']!['notnull'], 1);
      expect(columns['action']!['dflt_value'], "'modify'");
      expect(columns['prior_existed']!['notnull'], 1);
      expect(columns['prior_existed']!['dflt_value'], '1');
      expect(columns['expected_exists']!['notnull'], 0);
      expect(columns['expected_checksum']!['notnull'], 0);
    });

    test('creates journal indexes and creation-order trigger', () async {
      final indexes = await database
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name = 'domain_action_journal'",
          )
          .get();
      expect(
        indexes.map((row) => row.data['name']),
        containsAll([
          'idx_domain_action_journal_task',
          'idx_domain_action_journal_status',
        ]),
      );

      final triggers = await database
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'trigger' "
            "AND name = 'trg_domain_action_journal_creation_order'",
          )
          .get();
      expect(triggers, hasLength(1));
    });
  });

  group('v5 to v6 migration', () {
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

    /// Rebuilds the schema v5 shape on a database created at v6.
    Future<void> downgradeToVersionFive(AppDatabase database) async {
      await database.customStatement('PRAGMA foreign_keys = OFF');
      await downgradeSchemaV10(database);
      await downgradeSchemaV7(database);
      await database.customStatement(
        'DROP TRIGGER IF EXISTS trg_domain_action_journal_creation_order',
      );
      await database.customStatement(
        'DROP TABLE IF EXISTS domain_action_journal',
      );
      await database.customStatement(
        'DROP TABLE IF EXISTS reversal_failure_reports',
      );
      await database.customStatement(
        'ALTER TABLE agent_tasks DROP COLUMN user_message_id',
      );
      await database.customStatement(
        'ALTER TABLE agent_tasks DROP COLUMN assistant_message_id',
      );
      await database.customStatement(
        'ALTER TABLE file_snapshots DROP COLUMN action',
      );
      await database.customStatement(
        'ALTER TABLE file_snapshots DROP COLUMN prior_existed',
      );
      await database.customStatement(
        'ALTER TABLE file_snapshots DROP COLUMN expected_exists',
      );
      await database.customStatement(
        'ALTER TABLE file_snapshots DROP COLUMN expected_checksum',
      );
      await database.customStatement('PRAGMA user_version = 5');
      await database.customStatement('PRAGMA foreign_keys = ON');
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'latentspace_v6_migration_',
      );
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

    test('upgrades v5 to v6 and preserves existing data', () async {
      final versionSix = openDatabase();
      final workspace = await WorkspaceRepository(versionSix.workspaceDao)
          .add(name: 'Workspace', rootUri: 'content://tree/workspace');
      final task = await AgentTaskRepository(versionSix.agentTaskDao)
          .create(userRequest: 'Preserve me', workspaceId: workspace.id);
      await versionSix.fileSnapshotDao.insertSnapshot(
        FileSnapshotsCompanion.insert(
          id: 'legacy-snapshot',
          taskId: task.id,
          originalPath: 'notes/a.txt',
          snapshotPath: '/tmp/legacy-snapshot-bytes',
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );

      await downgradeToVersionFive(versionSix);
      await closeDatabase(versionSix);

      final upgraded = openDatabase();

      final version = await upgraded
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.data['user_version'], 11);

      expect(await upgraded.workspaceDao.findById(workspace.id), isNotNull);
      expect(await upgraded.agentTaskDao.findById(task.id), isNotNull);

      final snapshot =
          (await upgraded
                  .customSelect(
                    "SELECT action, prior_existed, expected_exists, "
                    "expected_checksum FROM file_snapshots "
                    "WHERE id = 'legacy-snapshot'",
                  )
                  .getSingle())
              .data;
      expect(snapshot['action'], 'modify');
      expect(snapshot['prior_existed'], 1);
      expect(snapshot['expected_exists'], isNull);
      expect(snapshot['expected_checksum'], isNull);
    });
  });
}
