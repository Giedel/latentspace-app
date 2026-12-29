import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory tempDir;
  late File dbFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('latentspace_v1_to_v9_');
    dbFile = File(p.join(tempDir.path, 'latentspace.sqlite'));
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('upgrades a genuine schema v1 SQLite database sequentially to v9', () async {
    // Construct an authentic v1 database directly with sqlite3 (NOT a
    // downgraded v9 database).
    final raw = sqlite3.open(dbFile.path);
    raw.execute('''
      CREATE TABLE workspaces (
        id TEXT NOT NULL PRIMARY KEY,
        name TEXT NOT NULL,
        root_uri TEXT NOT NULL UNIQUE,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');
    raw.execute('''
      CREATE TABLE agent_tasks (
        id TEXT NOT NULL PRIMARY KEY,
        workspace_id TEXT REFERENCES workspaces(id) ON DELETE SET NULL,
        workspace_label TEXT,
        title TEXT,
        user_request TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'queued',
        attempt_count INTEGER NOT NULL DEFAULT 1,
        validation_status TEXT NOT NULL DEFAULT 'not_required',
        result_payload TEXT,
        error_details TEXT,
        created_at INTEGER NOT NULL,
        started_at INTEGER,
        completed_at INTEGER,
        validated_at INTEGER
      );
    ''');
    raw.execute('''
      CREATE TABLE agent_events (
        id TEXT NOT NULL PRIMARY KEY,
        task_id TEXT NOT NULL REFERENCES agent_tasks(id) ON DELETE CASCADE,
        attempt_number INTEGER NOT NULL DEFAULT 1,
        sequence INTEGER NOT NULL,
        event_type TEXT NOT NULL,
        description TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'running',
        tool_call_id TEXT,
        metadata_json TEXT,
        started_at INTEGER NOT NULL,
        completed_at INTEGER
      );
    ''');
    raw.execute('''
      CREATE TABLE agent_tool_calls (
        id TEXT NOT NULL PRIMARY KEY,
        task_id TEXT NOT NULL REFERENCES agent_tasks(id) ON DELETE CASCADE,
        attempt_number INTEGER NOT NULL DEFAULT 1,
        tool_name TEXT NOT NULL,
        arguments_json TEXT NOT NULL,
        risk_level TEXT NOT NULL,
        approval_state TEXT NOT NULL,
        result_json TEXT,
        error_details TEXT,
        created_at INTEGER NOT NULL,
        completed_at INTEGER
      );
    ''');
    raw.execute('''
      CREATE TABLE file_snapshots (
        id TEXT NOT NULL PRIMARY KEY,
        task_id TEXT NOT NULL REFERENCES agent_tasks(id) ON DELETE CASCADE,
        tool_call_id TEXT,
        workspace_id TEXT REFERENCES workspaces(id) ON DELETE SET NULL,
        original_path TEXT NOT NULL,
        snapshot_path TEXT NOT NULL,
        checksum TEXT,
        created_at INTEGER NOT NULL,
        restored_at INTEGER
      );
    ''');
    raw.execute('''
      CREATE TABLE app_settings (
        key TEXT NOT NULL PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    final nowSec = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch ~/ 1000;
    raw.execute(
      "INSERT INTO workspaces VALUES ('ws-v1', 'Legacy WS', 'content://tree/v1', $nowSec, $nowSec)",
    );
    raw.execute(
      "INSERT INTO agent_tasks VALUES ('task-v1', 'ws-v1', 'Legacy WS', 'Legacy', 'Old request', 'completed', 1, 'not_required', 'ok', NULL, $nowSec, $nowSec, $nowSec, NULL)",
    );
    raw.execute(
      "INSERT INTO file_snapshots VALUES ('snap-v1', 'task-v1', NULL, 'ws-v1', 'a.txt', '/tmp/a', NULL, $nowSec, NULL)",
    );
    raw.execute(
      "INSERT INTO app_settings VALUES ('theme_mode', 'dark', $nowSec)",
    );
    raw.execute('PRAGMA user_version = 1');
    raw.close();

    // Open with AppDatabase so Drift runs every migration step v1 -> v9.
    final db = AppDatabase(NativeDatabase(dbFile));
    final versionRow = await db.customSelect('PRAGMA user_version').getSingle();
    expect(versionRow.read<int>('user_version'), 9);

    final integrityRow = await db
        .customSelect('PRAGMA integrity_check')
        .getSingle();
    expect(integrityRow.data.values.first, 'ok');

    // Original v1 data survived intact.
    expect((await db.workspaceDao.findById('ws-v1'))?.name, 'Legacy WS');
    expect(
      (await db.agentTaskDao.findById('task-v1'))?.userRequest,
      'Old request',
    );
    expect((await db.settingsDao.getValue('theme_mode')), 'dark');
    expect(
      (await db.fileSnapshotDao.getForTask('task-v1')).single.id,
      'snap-v1',
    );

    // New v5-v9 tables accept and persist data cleanly.
    final note = await NotesService(db.notesDao)
        .createNote(title: 'Post-upgrade', content: 'Notes work');
    await db.todoItemDao.insertTodo(
      TodoItemsCompanion.insert(
        id: 'todo-v9',
        title: 'Todos work',
        createdAt: DateTime.utc(2026, 12, 25),
        updatedAt: DateTime.utc(2026, 12, 25),
      ),
    );
    final categories = await db.financeCategoryDao.getActiveCategories();
    expect(categories, isNotEmpty);
    await MemoryService(
      items: db.memoryItemDao,
      tags: db.memoryTagDao,
      links: db.memoryLinkDao,
      events: db.memoryEventDao,
      settings: SettingsRepository(db.settingsDao),
    ).contribute(
      const MemoryContribution(
        value: 'Memories work after v1->v9 upgrade',
        kind: MemoryKind.fact,
        source: MemorySource(type: MemorySourceType.user, label: 'User'),
      ),
    );
    await db.close();

    // Reopen and confirm durability across restart.
    final reopened = AppDatabase(NativeDatabase(dbFile));
    addTearDown(reopened.close);
    expect(
      (await NotesService(
        reopened.notesDao,
      ).listActiveNotes()).map((n) => n.id),
      [note.id],
    );
    expect((await reopened.todoItemDao.getActiveTodos()).single.id, 'todo-v9');
    final mem = await MemoryService(
      items: reopened.memoryItemDao,
      tags: reopened.memoryTagDao,
      links: reopened.memoryLinkDao,
      events: reopened.memoryEventDao,
      settings: SettingsRepository(reopened.settingsDao),
    ).query(const MemoryQuery());
    expect(mem.single.item.value, 'Memories work after v1->v9 upgrade');
  });
}
