import 'package:flutter_test/flutter_test.dart';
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

  group('parent reminder lifecycle', () {
    test('deleting an event disables its linked reminders only', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final other = await service.createEvent(
        title: 'Other',
        startAt: base,
        endAt: base,
      );
      final linked = await service.createReminder(
        triggerAt: base,
        eventId: event.id,
      );
      final unrelated = await service.createReminder(
        triggerAt: base,
        eventId: other.id,
      );

      await service.deleteEvent(event.id);

      expect((await database.reminderDao.findById(linked.id))!.deletedAt, now);
      expect(
        (await database.reminderDao.findById(unrelated.id))!.deletedAt,
        isNull,
      );
    });

    test('restoring an event does not resurrect its reminders', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final linked = await service.createReminder(
        triggerAt: base,
        eventId: event.id,
      );
      await service.deleteEvent(event.id);

      await service.restoreEvent(event.id);

      expect((await service.getEvent(event.id))!.deletedAt, isNull);
      expect(
        (await database.reminderDao.findById(linked.id))!.deletedAt,
        isNotNull,
      );
      expect(await service.getReminder(linked.id), isNull);
    });

    test('completing a todo disables its linked reminders', () async {
      final todo = await service.createTodo(title: 'Todo');
      final linked = await service.createReminder(
        triggerAt: base,
        todoId: todo.id,
      );

      await service.completeTodo(todo.id);

      expect((await database.reminderDao.findById(linked.id))!.deletedAt, now);
    });

    test('deleting a todo disables its linked reminders', () async {
      final todo = await service.createTodo(title: 'Todo');
      final linked = await service.createReminder(
        triggerAt: base,
        todoId: todo.id,
      );

      await service.deleteTodo(todo.id);

      expect((await database.reminderDao.findById(linked.id))!.deletedAt, now);
    });

    test('restoring a todo does not resurrect its reminders', () async {
      final todo = await service.createTodo(title: 'Todo');
      final linked = await service.createReminder(
        triggerAt: base,
        todoId: todo.id,
      );
      await service.deleteTodo(todo.id);

      await service.restoreTodo(todo.id);

      expect((await service.getTodo(todo.id))!.deletedAt, isNull);
      expect(
        (await database.reminderDao.findById(linked.id))!.deletedAt,
        isNotNull,
      );
      expect(await service.getReminder(linked.id), isNull);
    });
  });
}
