import 'package:drift/drift.dart';

import '../app_database.dart';
import '../converters/utc_epoch_millis_converter.dart';
import '../tables/todo_items_table.dart';

part 'todo_item_dao.g.dart';

/// Persistence access for to-do items.
///
/// Completion policy, validation, and time-zone handling belong to the
/// Scheduling domain service; this DAO only performs typed reads and writes.
@DriftAccessor(tables: [TodoItems])
class TodoItemDao extends DatabaseAccessor<AppDatabase>
    with _$TodoItemDaoMixin {
  TodoItemDao(super.db);

  /// Deterministic ordering: dated items first by due date, undated last.
  List<OrderingTerm Function($TodoItemsTable)> get _byDueDate => [
    (t) => OrderingTerm.asc(t.dueAt.isNull()),
    (t) => OrderingTerm.asc(t.dueAt),
    (t) => OrderingTerm.asc(t.id),
  ];

  Future<void> insertTodo(TodoItemsCompanion todo) =>
      into(todoItems).insert(todo);

  /// Returns the item regardless of its soft-delete state, or null.
  Future<TodoItem?> findById(String id) =>
      (select(todoItems)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<TodoItem>> getActiveTodos({int? limit}) {
    final query = select(todoItems)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy(_byDueDate);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Active, not-completed items in the same due-date order.
  ///
  /// The completion filter runs in SQL, so [limit] bounds the rows read into
  /// memory instead of only the rows returned.
  Future<List<TodoItem>> getOpenTodos({int? limit}) {
    final query = select(todoItems)
      ..where((t) => t.deletedAt.isNull() & t.completedAt.isNull())
      ..orderBy(_byDueDate);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Open (not done) active items with a due time at or after [from].
  Future<List<TodoItem>> getUpcomingTodos(DateTime from, {int? limit}) {
    final query = select(todoItems)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.completedAt.isNull() &
            t.dueAt.isBiggerOrEqualValue(toUtcEpochMillis(from)),
      )
      ..orderBy([
        (t) => OrderingTerm.asc(t.dueAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  Future<List<TodoItem>> getCompletedTodos({int? limit}) {
    final query = select(todoItems)
      ..where((t) => t.deletedAt.isNull() & t.completedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.completedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  Future<List<TodoItem>> getDeletedTodos({int? limit}) {
    final query = select(todoItems)
      ..where((t) => t.deletedAt.isNotNull())
      ..orderBy([
        (t) => OrderingTerm.desc(t.deletedAt),
        (t) => OrderingTerm.asc(t.id),
      ]);
    if (limit != null) query.limit(limit);
    return query.get();
  }

  /// Updates an existing item and always writes [updatedAt].
  ///
  /// Passing a [completedAt] value marks the item done; passing
  /// `Value(null)` reopens it. Returns the number of affected rows.
  Future<int> updateTodo(
    String id, {
    Value<String> title = const Value.absent(),
    Value<String?> details = const Value.absent(),
    Value<DateTime?> dueAt = const Value.absent(),
    Value<DateTime?> completedAt = const Value.absent(),
    Value<String?> listId = const Value.absent(),
    required DateTime updatedAt,
  }) {
    return (update(todoItems)..where((t) => t.id.equals(id))).write(
      TodoItemsCompanion(
        title: title,
        details: details,
        dueAt: dueAt,
        completedAt: completedAt,
        listId: listId,
        updatedAt: Value(updatedAt),
      ),
    );
  }

  /// Marks an active item deleted. Returns 0 when it is missing or already
  /// deleted.
  Future<int> softDeleteTodo(String id, {required DateTime deletedAt}) {
    return (update(
      todoItems,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      TodoItemsCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Erases a soft-deleted row for good. Returns 0 when it is missing or
  /// active, so an active row can never be erased by mistake.
  Future<int> permanentlyDeleteTodo(String id) => (delete(
    todoItems,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).go();

  /// Clears the soft-delete marker. Returns 0 when the item is missing or
  /// already active.
  Future<int> restoreTodo(String id, {required DateTime updatedAt}) {
    return (update(
      todoItems,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).write(
      TodoItemsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(updatedAt),
      ),
    );
  }
}
