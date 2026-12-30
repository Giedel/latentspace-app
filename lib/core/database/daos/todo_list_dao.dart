import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/todo_lists_table.dart';

part 'todo_list_dao.g.dart';

/// Persistence access for to-do lists.
@DriftAccessor(tables: [TodoLists])
class TodoListDao extends DatabaseAccessor<AppDatabase>
    with _$TodoListDaoMixin {
  TodoListDao(super.db);

  Future<void> insertList(TodoListsCompanion row) =>
      into(todoLists).insert(row);

  /// Writes [changes] to [id]. Returns 0 when the row is missing or deleted.
  Future<int> updateList(String id, TodoListsCompanion changes) => (update(
    todoLists,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(changes);

  /// Returns the row regardless of its soft-delete state, or null.
  Future<TodoList?> findById(String id) =>
      (select(todoLists)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Active rows, by name.
  Future<List<TodoList>> getActiveLists({int? limit}) {
    final query = select(todoLists)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm.asc(t.name.lower()),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Soft-deleted rows, most recently deleted first.
  Future<List<TodoList>> getDeletedLists({int? limit}) {
    final query = select(todoLists)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Marks an active row deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteList(String id, {required DateTime deletedAt}) =>
      updateList(
        id,
        TodoListsCompanion(
          deletedAt: Value(deletedAt),
          updatedAt: Value(deletedAt),
        ),
      );

  /// Clears the soft-delete marker. Returns 0 when the row is missing or
  /// already active.
  Future<int> restoreList(String id, {required DateTime updatedAt}) =>
      (update(
        todoLists,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
        TodoListsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(updatedAt),
        ),
      );

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteList(String id) => (delete(
    todoLists,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();
}
