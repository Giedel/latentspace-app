import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/workspaces_table.dart';

part 'workspace_dao.g.dart';

@DriftAccessor(tables: [Workspaces])
class WorkspaceDao extends DatabaseAccessor<AppDatabase>
    with _$WorkspaceDaoMixin {
  WorkspaceDao(super.db);

  Stream<List<Workspace>> watchAll() {
    return (select(
      workspaces,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();
  }

  Future<List<Workspace>> getAll() {
    return (select(
      workspaces,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
  }

  Future<Workspace?> findById(String id) {
    return (select(
      workspaces,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<Workspace?> findByRootUri(String rootUri) {
    return (select(
      workspaces,
    )..where((t) => t.rootUri.equals(rootUri))).getSingleOrNull();
  }

  Future<void> insertWorkspace(WorkspacesCompanion workspace) {
    return into(workspaces).insert(workspace);
  }

  Future<bool> rename(String id, String name, {DateTime? updatedAt}) async {
    final rows = await (update(workspaces)..where((t) => t.id.equals(id)))
        .write(
          WorkspacesCompanion(
            name: Value(name),
            updatedAt: Value(updatedAt ?? DateTime.now()),
          ),
        );
    return rows > 0;
  }

  Future<int> deleteWorkspace(String id) {
    return (delete(workspaces)..where((t) => t.id.equals(id))).go();
  }
}
