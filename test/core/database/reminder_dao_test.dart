import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/reminder_dao.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ReminderDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() {
    database = createTestDatabase();
    dao = database.reminderDao;
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> insertEvent(String id) {
    return database.scheduleEventDao.insertEvent(
      ScheduleEventsCompanion.insert(
        id: id,
        title: 'Event $id',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
        createdAt: base,
        updatedAt: base,
      ),
    );
  }

  Future<void> insertTodo(String id) {
    return database.todoItemDao.insertTodo(
      TodoItemsCompanion.insert(
        id: id,
        title: 'Todo $id',
        createdAt: base,
        updatedAt: base,
      ),
    );
  }

  Future<Reminder> insertReminder({
    String id = 'reminder-1',
    String? title = 'Ping',
    DateTime? triggerAt,
    String? eventId,
    String? todoId,
    DateTime? deliveredAt,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final created = createdAt ?? base;
    await dao.insertReminder(
      RemindersCompanion.insert(
        id: id,
        title: Value(title),
        triggerAt: triggerAt ?? base,
        eventId: Value(eventId),
        todoId: Value(todoId),
        deliveredAt: Value(deliveredAt),
        createdAt: created,
        updatedAt: updatedAt ?? created,
        deletedAt: Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads a standalone reminder', () async {
      final reminder = await insertReminder(title: 'Call mom');

      expect(reminder.id, 'reminder-1');
      expect(reminder.title, 'Call mom');
      expect(reminder.triggerAt, base);
      expect(reminder.eventId, isNull);
      expect(reminder.todoId, isNull);
      expect(reminder.deliveredAt, isNull);
    });

    test('links a reminder to an event or a to-do item', () async {
      await insertEvent('event-1');
      await insertTodo('todo-1');

      final forEvent = await insertReminder(
        id: 'for-event',
        title: null,
        eventId: 'event-1',
      );
      final forTodo = await insertReminder(
        id: 'for-todo',
        title: null,
        todoId: 'todo-1',
      );

      expect(forEvent.eventId, 'event-1');
      expect(forEvent.todoId, isNull);
      expect(forTodo.todoId, 'todo-1');
      expect(forTodo.eventId, isNull);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('stores the trigger instant as UTC epoch milliseconds', () async {
      final local = DateTime(2026, 3, 1, 10, 30);
      await insertReminder(id: 'reminder-1', triggerAt: local);

      final row = await database
          .customSelect(
            'SELECT trigger_at FROM reminders WHERE id = ?',
            variables: [Variable.withString('reminder-1')],
          )
          .getSingle();

      expect(row.data['trigger_at'], local.toUtc().millisecondsSinceEpoch);

      final reminder = await dao.findById('reminder-1');
      expect(reminder!.triggerAt.isUtc, isTrue);
      expect(reminder.triggerAt.millisecondsSinceEpoch, row.data['trigger_at']);
    });
  });

  group('listing', () {
    test('lists pending reminders soonest first', () async {
      await insertReminder(
        id: 'later',
        triggerAt: base.add(const Duration(hours: 2)),
      );
      await insertReminder(id: 'soon', triggerAt: base);
      await insertReminder(
        id: 'delivered',
        triggerAt: base.subtract(const Duration(hours: 1)),
        deliveredAt: base,
      );
      await insertReminder(
        id: 'deleted',
        triggerAt: base.subtract(const Duration(hours: 2)),
        deletedAt: base,
      );

      final reminders = await dao.getPendingReminders();

      expect(reminders.map((reminder) => reminder.id), ['soon', 'later']);
    });

    test(
      'lists upcoming undelivered reminders at or after an instant',
      () async {
        await insertReminder(
          id: 'past',
          triggerAt: base.subtract(const Duration(hours: 1)),
        );
        await insertReminder(id: 'now', triggerAt: base);
        await insertReminder(
          id: 'future',
          triggerAt: base.add(const Duration(hours: 1)),
        );

        final reminders = await dao.getUpcomingReminders(base);

        expect(reminders.map((reminder) => reminder.id), ['now', 'future']);
      },
    );

    test('lists due undelivered reminders at or before an instant', () async {
      await insertReminder(
        id: 'past',
        triggerAt: base.subtract(const Duration(hours: 1)),
      );
      await insertReminder(id: 'now', triggerAt: base);
      await insertReminder(
        id: 'future',
        triggerAt: base.add(const Duration(hours: 1)),
      );

      final reminders = await dao.getDueReminders(base);

      expect(reminders.map((reminder) => reminder.id), ['past', 'now']);
    });

    test('lists delivered reminders newest delivery first', () async {
      await insertReminder(
        id: 'old',
        deliveredAt: base.add(const Duration(hours: 1)),
      );
      await insertReminder(
        id: 'new',
        deliveredAt: base.add(const Duration(hours: 2)),
      );
      await insertReminder(id: 'pending');

      final reminders = await dao.getDeliveredReminders();

      expect(reminders.map((reminder) => reminder.id), ['new', 'old']);
    });

    test('filters reminders by their event or to-do link', () async {
      await insertEvent('event-1');
      await insertTodo('todo-1');
      await insertReminder(id: 'event-a', eventId: 'event-1');
      await insertReminder(id: 'event-b', eventId: 'event-1');
      await insertReminder(id: 'todo-a', todoId: 'todo-1');
      await insertReminder(id: 'standalone');
      await insertReminder(id: 'deleted', eventId: 'event-1', deletedAt: base);

      expect((await dao.getRemindersForEvent('event-1')).map((r) => r.id), [
        'event-a',
        'event-b',
      ]);
      expect((await dao.getRemindersForTodo('todo-1')).map((r) => r.id), [
        'todo-a',
      ]);
    });

    test('lists deleted reminders only', () async {
      await insertReminder(id: 'active');
      await insertReminder(id: 'deleted', deletedAt: base);

      expect((await dao.getDeletedReminders()).map((reminder) => reminder.id), [
        'deleted',
      ]);
    });

    test('pages upcoming reminders by trigger instant and id', () async {
      await insertReminder(id: 'a', triggerAt: base);
      await insertReminder(id: 'b', triggerAt: base);
      await insertReminder(id: 'c', triggerAt: base);
      await insertReminder(
        id: 'd',
        triggerAt: base.add(const Duration(hours: 1)),
      );

      final first = await dao.getUpcomingReminders(base, limit: 2);
      final second = await dao.getUpcomingReminders(
        base,
        limit: 2,
        afterTriggerAt: first.last.triggerAt,
        afterId: first.last.id,
      );
      final third = await dao.getUpcomingReminders(
        base,
        limit: 2,
        afterTriggerAt: second.last.triggerAt,
        afterId: second.last.id,
      );

      expect(first.map((r) => r.id), ['a', 'b']);
      expect(second.map((r) => r.id), ['c', 'd']);
      expect(third, isEmpty);
    });

    test('pages due reminders by trigger instant and id', () async {
      final later = base.add(const Duration(minutes: 1));
      await insertReminder(id: 'a', triggerAt: base);
      await insertReminder(id: 'b', triggerAt: base);
      await insertReminder(id: 'c', triggerAt: later);
      await insertReminder(
        id: 'future',
        triggerAt: later.add(const Duration(hours: 1)),
      );

      final first = await dao.getDueReminders(later, limit: 2);
      final second = await dao.getDueReminders(
        later,
        limit: 2,
        afterTriggerAt: first.last.triggerAt,
        afterId: first.last.id,
      );

      expect(first.map((r) => r.id), ['a', 'b']);
      expect(second.map((r) => r.id), ['c']);
    });

    test('respects a list limit', () async {
      await insertReminder(id: 'a', triggerAt: base);
      await insertReminder(
        id: 'b',
        triggerAt: base.add(const Duration(hours: 1)),
      );

      expect((await dao.getPendingReminders(limit: 1)).map((r) => r.id), ['a']);
    });
  });

  group('delivery', () {
    test('marks a reminder delivered exactly once', () async {
      await insertReminder();
      final deliveredAt = base.add(const Duration(minutes: 5));

      final first = await dao.markDelivered(
        'reminder-1',
        deliveredAt: deliveredAt,
      );

      expect(first, 1);
      final delivered = await dao.findById('reminder-1');
      expect(delivered!.deliveredAt, deliveredAt);
      expect(delivered.updatedAt, deliveredAt);

      final second = await dao.markDelivered(
        'reminder-1',
        deliveredAt: deliveredAt.add(const Duration(minutes: 1)),
      );

      expect(second, 0);
      final unchanged = await dao.findById('reminder-1');
      expect(unchanged!.deliveredAt, deliveredAt);
      expect(unchanged.updatedAt, deliveredAt);
    });

    test('marking an unknown reminder delivered affects no rows', () async {
      expect(await dao.markDelivered('missing', deliveredAt: base), 0);
    });

    test('a delivered reminder leaves the due and pending lists', () async {
      await insertReminder(triggerAt: base);

      expect(await dao.getDueReminders(base), hasLength(1));
      await dao.markDelivered('reminder-1', deliveredAt: base);
      expect(await dao.getDueReminders(base), isEmpty);
      expect(await dao.getPendingReminders(), isEmpty);
    });
  });

  group('update', () {
    test('updates fields and updatedAt', () async {
      await insertReminder();
      await insertEvent('event-1');
      final updatedAt = base.add(const Duration(days: 1));
      final triggerAt = base.add(const Duration(days: 2));

      final rows = await dao.updateReminder(
        'reminder-1',
        title: const Value('New title'),
        triggerAt: Value(triggerAt),
        eventId: const Value('event-1'),
        updatedAt: updatedAt,
      );

      expect(rows, 1);
      final reminder = await dao.findById('reminder-1');
      expect(reminder!.title, 'New title');
      expect(reminder.triggerAt, triggerAt);
      expect(reminder.eventId, 'event-1');
      expect(reminder.updatedAt, updatedAt);
    });

    test('clears a link with Value(null)', () async {
      await insertEvent('event-1');
      await insertReminder(eventId: 'event-1');

      await dao.updateReminder(
        'reminder-1',
        eventId: const Value(null),
        updatedAt: base,
      );

      expect((await dao.findById('reminder-1'))!.eventId, isNull);
    });

    test('updating an unknown id writes nothing', () async {
      final rows = await dao.updateReminder(
        'missing',
        title: const Value('New'),
        updatedAt: base,
      );

      expect(rows, 0);
    });
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertReminder();
      final deletedAt = base.add(const Duration(days: 1));

      final rows = await dao.softDeleteReminder(
        'reminder-1',
        deletedAt: deletedAt,
      );

      expect(rows, 1);
      final reminder = await dao.findById('reminder-1');
      expect(reminder!.deletedAt, deletedAt);
      expect(reminder.updatedAt, deletedAt);
    });

    test('restores a deleted reminder', () async {
      await insertReminder(deletedAt: base);
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreReminder(
        'reminder-1',
        updatedAt: restoredAt,
      );

      expect(rows, 1);
      final reminder = await dao.findById('reminder-1');
      expect(reminder!.deletedAt, isNull);
      expect(reminder.updatedAt, restoredAt);
    });

    test('soft deleting an already-deleted reminder changes nothing', () async {
      await insertReminder(deletedAt: base, updatedAt: base);

      final rows = await dao.softDeleteReminder(
        'reminder-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(rows, 0);
      expect((await dao.findById('reminder-1'))!.deletedAt, base);
    });
  });
}
