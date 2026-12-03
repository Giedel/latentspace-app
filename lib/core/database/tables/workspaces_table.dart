import 'package:drift/drift.dart';

/// Approved sandbox roots the agent may operate within.
///
/// A workspace is identified by [id] and points at a user-selected Storage
/// Access Framework tree URI ([rootUri]). Workspaces are never inferred by the
/// agent; the user must add them explicitly.
@DataClassName('Workspace')
class Workspaces extends Table {
  TextColumn get id => text()();

  TextColumn get name => text().withLength(min: 1, max: 200)();

  /// Persisted SAF tree URI granting access to the workspace root.
  TextColumn get rootUri => text().unique()();

  DateTimeColumn get createdAt => dateTime()();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
