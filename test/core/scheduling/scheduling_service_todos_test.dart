import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'scheduling_service_test_context.dart';

void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
  });

  setUp(setUpSchedulingService);
  tearDown(() async {
    await database.close();
  });

  group('createTodo', () {
    test('creates a trimmed todo with injected id and clock', () async {
      final todo = await service.createTodo(
        title: '  Buy milk  ',
        details: 'Two liters',
        dueAt: base,
      );

      expect(todo.id, 'id-1');
      expect(todo.title, 'Buy milk');
      expect(todo.details, 'Two liters');
      expect(todo.dueAt, base);
      expect(todo.completedAt, isNull);
      expect(todo.createdAt, now);
      expect(todo.updatedAt, now);
    });

    test('creates an undated todo', () async {
      final todo = await service.createTodo(title: 'Someday');

      expect(todo.dueAt, isNull);
    });

    test('stores a local due instant as UTC', () async {
      final local = DateTime(2026, 3, 1, 10, 30);

      final todo = await service.createTodo(title: 'Local', dueAt: local);

      expect(todo.dueAt!.isUtc, isTrue);
      expect(todo.dueAt, local.toUtc());
    });

    test('rejects an empty title', () async {
      await expectLater(
        service.createTodo(title: '   '),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an oversized title', () async {
      await expectLater(
        service.createTodo(title: 'x' * 201),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('getTodo', () {
    test('returns an active todo', () async {
      final created = await service.createTodo(title: 'Buy milk');

      expect((await service.getTodo(created.id))?.title, 'Buy milk');
    });

    test('returns null for a missing id', () async {
      expect(await service.getTodo('missing'), isNull);
    });

    test('returns null for a soft-deleted todo', () async {
      final created = await service.createTodo(title: 'Buy milk');
      await service.deleteTodo(created.id);

      expect(await service.getTodo(created.id), isNull);
    });
  });

  group('updateTodo', () {
    test('updates provided fields and updatedAt', () async {
      final created = await service.createTodo(title: 'Old');
      now = now.add(const Duration(hours: 1));

      final updated = await service.updateTodo(
        created.id,
        title: ' New ',
        details: 'Details',
        dueAt: base,
      );

      expect(updated.title, 'New');
      expect(updated.details, 'Details');
      expect(updated.dueAt, base);
      expect(updated.updatedAt, now);
    });

    test('leaves omitted fields unchanged', () async {
      final created = await service.createTodo(
        title: 'Keep',
        details: 'Keep me',
        dueAt: base,
      );

      final updated = await service.updateTodo(created.id, title: 'Renamed');

      expect(updated.title, 'Renamed');
      expect(updated.details, 'Keep me');
      expect(updated.dueAt, base);
    });

    test('rejects an empty title', () async {
      final created = await service.createTodo(title: 'Valid');

      await expectLater(
        service.updateTodo(created.id, title: '   '),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an unknown id', () async {
      await expectLater(
        service.updateTodo('missing', title: 'New'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an already-deleted todo', () async {
      final created = await service.createTodo(title: 'Gone');
      await service.deleteTodo(created.id);

      await expectLater(
        service.updateTodo(created.id, title: 'New'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('clears the due date only with the explicit flag', () async {
      final created = await service.createTodo(title: 'Dated', dueAt: base);

      final cleared = await service.updateTodo(created.id, clearDueAt: true);

      expect(cleared.dueAt, isNull);
      expect(cleared.title, 'Dated');
    });

    test('rejects setting and clearing the due date at once', () async {
      final created = await service.createTodo(title: 'Dated', dueAt: base);

      await expectLater(
        service.updateTodo(created.id, dueAt: base, clearDueAt: true),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('listOpenTodos', () {
    test('returns only active, not-completed todos', () async {
      final open = await service.createTodo(title: 'Open');
      final done = await service.createTodo(title: 'Done');
      await service.completeTodo(done.id);
      final deleted = await service.createTodo(title: 'Deleted');
      await service.deleteTodo(deleted.id);

      final result = await service.listOpenTodos();

      expect(result.map((todo) => todo.id), [open.id]);
    });

    test('rejects an out-of-range limit', () async {
      await expectLater(
        service.listOpenTodos(limit: 0),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('completeTodo and reopenTodo', () {
    test('completing sets completedAt and updatedAt', () async {
      final created = await service.createTodo(title: 'Do it');

      final completed = await service.completeTodo(created.id);

      expect(completed.completedAt, now);
      expect(completed.updatedAt, now);
    });

    test('completing twice throws', () async {
      final created = await service.createTodo(title: 'Do it');
      await service.completeTodo(created.id);

      await expectLater(
        service.completeTodo(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('completing an unknown id throws', () async {
      await expectLater(
        service.completeTodo('missing'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('completing a deleted todo throws', () async {
      final created = await service.createTodo(title: 'Do it');
      await service.deleteTodo(created.id);

      await expectLater(
        service.completeTodo(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('reopening clears completedAt', () async {
      final created = await service.createTodo(title: 'Do it');
      await service.completeTodo(created.id);
      now = now.add(const Duration(hours: 1));

      final reopened = await service.reopenTodo(created.id);

      expect(reopened.completedAt, isNull);
      expect(reopened.updatedAt, now);
    });

    test('reopening an open todo throws', () async {
      final created = await service.createTodo(title: 'Do it');

      await expectLater(
        service.reopenTodo(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('reopening an unknown id throws', () async {
      await expectLater(
        service.reopenTodo('missing'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('deleteTodo and restoreTodo', () {
    test('soft deletes a todo', () async {
      final created = await service.createTodo(title: 'Delete me');

      await service.deleteTodo(created.id);

      final row = await database.todoItemDao.findById(created.id);
      expect(row!.deletedAt, now);
      expect(await service.getTodo(created.id), isNull);
    });

    test('deleting twice throws the documented not-found error', () async {
      final created = await service.createTodo(title: 'Delete me');
      await service.deleteTodo(created.id);

      await expectLater(
        service.deleteTodo(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('restores a deleted todo', () async {
      final created = await service.createTodo(title: 'Restore me');
      await service.deleteTodo(created.id);
      now = now.add(const Duration(days: 1));

      await service.restoreTodo(created.id);

      final restored = await service.getTodo(created.id);
      expect(restored!.deletedAt, isNull);
      expect(restored.updatedAt, now);
    });

    test('restoring an active todo throws', () async {
      final created = await service.createTodo(title: 'Active');

      await expectLater(
        service.restoreTodo(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });
}
