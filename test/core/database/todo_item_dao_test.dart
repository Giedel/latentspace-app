import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/todo_item_dao.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late TodoItemDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() {
    database = createTestDatabase();
    dao = database.todoItemDao;
  });

  tearDown(() async {
    await database.close();
  });

  Future<TodoItem> insertTodo({
    String id = 'todo-1',
    String title = 'Buy milk',
    String? details,
    DateTime? dueAt,
    DateTime? completedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final created = createdAt ?? base;
    await dao.insertTodo(
      TodoItemsCompanion.insert(
        id: id,
        title: title,
        details: Value(details),
        dueAt: Value(dueAt),
        completedAt: Value(completedAt),
        createdAt: created,
        updatedAt: updatedAt ?? created,
        deletedAt: Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads an item', () async {
      final item = await insertTodo(
        title: 'File taxes',
        details: 'Bring receipts',
        dueAt: base.add(const Duration(days: 3)),
      );

      expect(item.id, 'todo-1');
      expect(item.title, 'File taxes');
      expect(item.details, 'Bring receipts');
      expect(item.dueAt, base.add(const Duration(days: 3)));
      expect(item.completedAt, isNull);
      expect(item.deletedAt, isNull);
    });

    test('allows an item without a due time', () async {
      final item = await insertTodo();

      expect(item.dueAt, isNull);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test(
      'stores due and completion instants as UTC epoch milliseconds',
      () async {
        final localDue = DateTime(2026, 3, 1, 10, 30);
        final localDone = DateTime(2026, 3, 2, 11);
        await insertTodo(id: 'todo-1', dueAt: localDue, completedAt: localDone);

        final row = await database
            .customSelect(
              'SELECT due_at, completed_at FROM todo_items WHERE id = ?',
              variables: [Variable.withString('todo-1')],
            )
            .getSingle();

        expect(row.data['due_at'], localDue.toUtc().millisecondsSinceEpoch);
        expect(
          row.data['completed_at'],
          localDone.toUtc().millisecondsSinceEpoch,
        );

        final item = await dao.findById('todo-1');
        expect(item!.dueAt!.isUtc, isTrue);
        expect(item.dueAt!.millisecondsSinceEpoch, row.data['due_at']);
      },
    );
  });

  group('listing', () {
    test('lists active items by due date with undated items last', () async {
      await insertTodo(id: 'undated');
      await insertTodo(id: 'later', dueAt: base.add(const Duration(days: 1)));
      await insertTodo(id: 'soon', dueAt: base);
      await insertTodo(id: 'deleted', deletedAt: base);

      final items = await dao.getActiveTodos();

      expect(items.map((item) => item.id), ['soon', 'later', 'undated']);
    });

    test('lists upcoming open items at or after the given instant', () async {
      await insertTodo(
        id: 'overdue',
        dueAt: base.subtract(const Duration(days: 1)),
      );
      await insertTodo(id: 'now', dueAt: base);
      await insertTodo(id: 'future', dueAt: base.add(const Duration(days: 1)));
      await insertTodo(
        id: 'done',
        dueAt: base.add(const Duration(days: 2)),
        completedAt: base,
      );
      await insertTodo(
        id: 'deleted',
        dueAt: base.add(const Duration(days: 3)),
        deletedAt: base,
      );
      await insertTodo(id: 'undated');

      final items = await dao.getUpcomingTodos(base);

      expect(items.map((item) => item.id), ['now', 'future']);
    });

    test('lists completed items newest completion first', () async {
      await insertTodo(
        id: 'old',
        completedAt: base.add(const Duration(days: 1)),
      );
      await insertTodo(
        id: 'new',
        completedAt: base.add(const Duration(days: 2)),
      );
      await insertTodo(id: 'open');

      final items = await dao.getCompletedTodos();

      expect(items.map((item) => item.id), ['new', 'old']);
    });

    test('lists deleted items only', () async {
      await insertTodo(id: 'active');
      await insertTodo(id: 'deleted', deletedAt: base);

      final items = await dao.getDeletedTodos();

      expect(items.map((item) => item.id), ['deleted']);
    });

    test('respects a list limit', () async {
      await insertTodo(id: 'a', dueAt: base);
      await insertTodo(id: 'b', dueAt: base.add(const Duration(days: 1)));

      final items = await dao.getActiveTodos(limit: 1);

      expect(items.map((item) => item.id), ['a']);
    });

    test('lists open items and applies the limit after completion', () async {
      await insertTodo(
        id: 'done',
        dueAt: base,
        completedAt: base.add(const Duration(hours: 1)),
      );
      await insertTodo(id: 'open', dueAt: base.add(const Duration(days: 1)));
      await insertTodo(id: 'deleted', deletedAt: base);
      await insertTodo(
        id: 'later',
        dueAt: base.add(const Duration(days: 2)),
      );

      final items = await dao.getOpenTodos(limit: 1);

      expect(items.map((item) => item.id), ['open']);
    });
  });

  group('update', () {
    test('updates fields and updatedAt', () async {
      await insertTodo(title: 'Old');
      final updatedAt = base.add(const Duration(days: 1));
      final dueAt = base.add(const Duration(days: 2));

      final rows = await dao.updateTodo(
        'todo-1',
        title: const Value('New'),
        details: const Value('More details'),
        dueAt: Value(dueAt),
        updatedAt: updatedAt,
      );

      expect(rows, 1);
      final item = await dao.findById('todo-1');
      expect(item!.title, 'New');
      expect(item.details, 'More details');
      expect(item.dueAt, dueAt);
      expect(item.updatedAt, updatedAt);
    });

    test('marks an item done and reopens it', () async {
      await insertTodo();
      final completedAt = base.add(const Duration(hours: 2));

      await dao.updateTodo(
        'todo-1',
        completedAt: Value(completedAt),
        updatedAt: completedAt,
      );
      expect((await dao.findById('todo-1'))!.completedAt, completedAt);

      final reopenedAt = base.add(const Duration(hours: 3));
      await dao.updateTodo(
        'todo-1',
        completedAt: const Value(null),
        updatedAt: reopenedAt,
      );

      final item = await dao.findById('todo-1');
      expect(item!.completedAt, isNull);
      expect(item.updatedAt, reopenedAt);
    });

    test('updating an unknown id writes nothing', () async {
      final rows = await dao.updateTodo(
        'missing',
        title: const Value('New'),
        updatedAt: base,
      );

      expect(rows, 0);
      expect(await dao.getActiveTodos(), isEmpty);
    });
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertTodo();
      final deletedAt = base.add(const Duration(days: 2));

      final rows = await dao.softDeleteTodo('todo-1', deletedAt: deletedAt);

      expect(rows, 1);
      final item = await dao.findById('todo-1');
      expect(item, isNotNull);
      expect(item!.deletedAt, deletedAt);
      expect(item.updatedAt, deletedAt);
    });

    test('deleted items disappear from active and upcoming lists', () async {
      await insertTodo(
        id: 'deleted',
        dueAt: base.add(const Duration(days: 1)),
        deletedAt: base,
      );

      expect(await dao.getActiveTodos(), isEmpty);
      expect(await dao.getUpcomingTodos(base), isEmpty);
    });

    test('restores a deleted item', () async {
      await insertTodo(deletedAt: base.add(const Duration(days: 1)));
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreTodo('todo-1', updatedAt: restoredAt);

      expect(rows, 1);
      final item = await dao.findById('todo-1');
      expect(item!.deletedAt, isNull);
      expect(item.updatedAt, restoredAt);
    });

    test('soft deleting an already-deleted item changes nothing', () async {
      await insertTodo(deletedAt: base, updatedAt: base);

      final rows = await dao.softDeleteTodo(
        'todo-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(rows, 0);
      expect((await dao.findById('todo-1'))!.deletedAt, base);
    });

    test('restoring an active item changes nothing', () async {
      await insertTodo();

      final rows = await dao.restoreTodo(
        'todo-1',
        updatedAt: base.add(const Duration(days: 3)),
      );

      expect(rows, 0);
      expect((await dao.findById('todo-1'))!.updatedAt, base);
    });
  });
}
