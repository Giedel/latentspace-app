import 'package:drift/drift.dart';

import 'agent_tasks_table.dart';

/// Outputs produced by a task (created files, diffs, summaries) shown during
/// final-result review and preserved in History.
@DataClassName('TaskArtifact')
class TaskArtifacts extends Table {
  TextColumn get id => text()();

  TextColumn get taskId =>
      text().references(AgentTasks, #id, onDelete: KeyAction.cascade)();

  /// Artifact category, e.g. `file`, `diff`, or `summary`.
  TextColumn get kind => text()();

  TextColumn get path => text().nullable()();

  TextColumn get diff => text().nullable()();

  TextColumn get summary => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
