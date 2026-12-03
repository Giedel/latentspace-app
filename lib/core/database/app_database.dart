import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'daos/agent_event_dao.dart';
import 'daos/agent_task_dao.dart';
import 'daos/agent_tool_call_dao.dart';
import 'daos/file_snapshot_dao.dart';
import 'daos/model_dao.dart';
import 'daos/settings_dao.dart';
import 'daos/workspace_dao.dart';
import 'tables/agent_events_table.dart';
import 'tables/agent_tasks_table.dart';
import 'tables/agent_tool_calls_table.dart';
import 'tables/app_settings_table.dart';
import 'tables/file_snapshots_table.dart';
import 'tables/local_models_table.dart';
import 'tables/task_artifacts_table.dart';
import 'tables/workspaces_table.dart';

part 'app_database.g.dart';

/// Central Drift database for LatentSpace.
///
/// Phase A introduces the agent-centric schema only. Existing model import and
/// inference code continues to use the filesystem and platform channels; this
/// database is additive and does not change runtime behavior.
@DriftDatabase(
  tables: [
    Workspaces,
    AgentTasks,
    AgentEvents,
    AgentToolCalls,
    TaskArtifacts,
    FileSnapshots,
    LocalModels,
    AppSettings,
  ],
  daos: [
    WorkspaceDao,
    AgentTaskDao,
    AgentEventDao,
    AgentToolCallDao,
    FileSnapshotDao,
    ModelDao,
    SettingsDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Opens the on-device database in the application support directory.
  AppDatabase.open() : super(_openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (m) async {
        await m.createAll();
      },
      onUpgrade: (m, from, to) async {
        if (from < 2) {
          await m.addColumn(fileSnapshots, fileSnapshots.kind);
        }
      },
      beforeOpen: (details) async {
        await customStatement('PRAGMA foreign_keys = ON');
        await customStatement('PRAGMA busy_timeout = 5000');
      },
    );
  }

  static QueryExecutor _openConnection() {
    return LazyDatabase(() async {
      final directory = await getApplicationSupportDirectory();
      final file = File(p.join(directory.path, 'latentspace.sqlite'));
      return NativeDatabase.createInBackground(
        file,
        setup: (db) {
          db.execute('PRAGMA journal_mode = WAL;');
          db.execute('PRAGMA synchronous = NORMAL;');
        },
      );
    });
  }
}
