import 'package:uuid/uuid.dart';

import '../app_database.dart';
import '../daos/workspace_dao.dart';

/// Thrown when a workspace is added with a root URI that already exists.
class WorkspaceAlreadyExistsException implements Exception {
  const WorkspaceAlreadyExistsException(this.rootUri);

  final String rootUri;

  @override
  String toString() =>
      'WorkspaceAlreadyExistsException: a workspace already uses $rootUri';
}

/// Coordinates validation and CRUD for approved agent workspaces.
class WorkspaceRepository {
  WorkspaceRepository(this._dao, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final WorkspaceDao _dao;
  final Uuid _uuid;

  Stream<List<Workspace>> watchAll() => _dao.watchAll();

  Future<List<Workspace>> getAll() => _dao.getAll();

  Future<Workspace?> findById(String id) => _dao.findById(id);

  /// Adds a user-approved workspace.
  ///
  /// Throws [ArgumentError] for empty inputs and
  /// [WorkspaceAlreadyExistsException] when the root URI is already registered.
  Future<Workspace> add({required String name, required String rootUri}) async {
    final trimmedName = name.trim();
    final trimmedUri = rootUri.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Workspace name must not be empty');
    }
    if (trimmedUri.isEmpty) {
      throw ArgumentError.value(
        rootUri,
        'rootUri',
        'Workspace root URI must not be empty',
      );
    }
    if (await _dao.findByRootUri(trimmedUri) != null) {
      throw WorkspaceAlreadyExistsException(trimmedUri);
    }

    final now = DateTime.now();
    final workspace = Workspace(
      id: _uuid.v4(),
      name: trimmedName,
      rootUri: trimmedUri,
      createdAt: now,
      updatedAt: now,
    );
    await _dao.insertWorkspace(
      WorkspacesCompanion.insert(
        id: workspace.id,
        name: workspace.name,
        rootUri: workspace.rootUri,
        createdAt: workspace.createdAt,
        updatedAt: workspace.updatedAt,
      ),
    );
    return workspace;
  }

  /// Renames a workspace. Returns false when the workspace does not exist.
  Future<bool> rename(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Workspace name must not be empty');
    }
    return _dao.rename(id, trimmed);
  }

  /// Removes a workspace.
  ///
  /// Task history is preserved: tasks referencing the workspace have their
  /// `workspaceId` set to null by the foreign-key rule and keep their label
  /// snapshot. Returns the number of removed workspace rows.
  Future<int> remove(String id) => _dao.deleteWorkspace(id);
}
