import 'package:drift/drift.dart';

import 'agent_tasks_table.dart';
import 'workspaces_table.dart';

/// Backup taken before an existing file is modified, enabling rollback.
///
/// Snapshots are linked to the task (and optionally the tool call) that caused
/// the change so users can recover original files after incorrect edits.
@DataClassName('FileSnapshot')
@TableIndex(name: 'idx_file_snapshots_task', columns: {#taskId})
class FileSnapshots extends Table {
  TextColumn get id => text()();

  TextColumn get taskId =>
      text().references(AgentTasks, #id, onDelete: KeyAction.cascade)();

  TextColumn get toolCallId => text().nullable()();

  TextColumn get workspaceId => text().nullable().references(
    Workspaces,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Path of the file that was modified.
  TextColumn get originalPath => text()();

  /// Path of the stored backup copy inside app storage.
  TextColumn get snapshotPath => text()();

  TextColumn get checksum => text().nullable()();

  /// `create`, `modify`, or `delete`, describing the mutation this snapshot
  /// protects.
  TextColumn get action => text().withDefault(const Constant('modify'))();

  /// Whether the path existed before the action.
  IntColumn get priorExisted => integer().withDefault(const Constant(1))();

  /// Expected existence after the action.
  ///
  /// Null for legacy rows whose expected state is unknown; such rows must
  /// never be reversed automatically.
  IntColumn get expectedExists => integer().nullable()();

  /// Expected content checksum after the action, or null when unknown.
  TextColumn get expectedChecksum => text().nullable()();

  /// Snapshot entry type: `file`, `directory`, or `symlink`.
  TextColumn get kind => text().withDefault(const Constant('file'))();

  DateTimeColumn get createdAt => dateTime()();

  /// Monotonically increasing insertion sequence assigned by SQLite.
  IntColumn get creationOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get restoredAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
