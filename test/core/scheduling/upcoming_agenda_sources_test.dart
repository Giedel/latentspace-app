import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/scheduling/scheduling_time.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  late DateTime now;

  final base = DateTime.utc(2026, 1, 1, 13);

  setUpAll(() {
    tzdata.initializeTimeZones();
  });

  setUp(() {
    database = createTestDatabase();
    now = DateTime.utc(2026, 1, 1, 12);
    service = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
  });

  tearDown(() async {
    await database.close();
  });

  group('getUpcoming', () {
    test('orders by instant, then kind, then id', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final reminder = await service.createReminder(
        title: 'Reminder',
        triggerAt: base,
      );
      final todo = await service.createTodo(title: 'Todo', dueAt: base);
      final secondEvent = await service.createEvent(
        title: 'Event 2',
        startAt: base,
        endAt: base,
      );

      final items = await service.getUpcoming();

      expect(items.map((item) => item.kind), [
        UpcomingKind.event,
        UpcomingKind.event,
        UpcomingKind.reminder,
        UpcomingKind.todo,
      ]);
      final eventIds = [event.id, secondEvent.id]..sort();
      expect(items.take(2).map((item) => item.sourceId), eventIds);
      expect(items[2].sourceId, reminder.id);
      expect(items[3].sourceId, todo.id);
    });

    test('caps the result at limit and validates it', () async {
      for (var i = 0; i < 3; i++) {
        await service.createEvent(
          title: 'Event $i',
          startAt: base.add(Duration(minutes: i)),
          endAt: base.add(Duration(minutes: i)),
        );
      }

      expect(await service.getUpcoming(limit: 2), hasLength(2));
      await expectLater(
        service.getUpcoming(limit: 0),
        throwsA(isA<SchedulingValidationException>()),
      );
      await expectLater(
        service.getUpcoming(limit: 201),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test(
      'lists a linked reminder as its own row with the parent title',
      () async {
        final event = await service.createEvent(
          title: 'Dentist',
          startAt: base.add(const Duration(hours: 2)),
          endAt: base.add(const Duration(hours: 3)),
        );
        final reminder = await service.createReminder(
          title: 'Leave now',
          triggerAt: base,
          eventId: event.id,
        );

        final items = await service.getUpcoming();

        expect(items, hasLength(2));
        final reminderItem = items.first;
        expect(reminderItem.kind, UpcomingKind.reminder);
        expect(reminderItem.sourceId, reminder.id);
        expect(reminderItem.title, 'Leave now');
        expect(reminderItem.subtitle, 'Dentist');
        expect(reminderItem.key, 'reminder:${reminder.id}');
        expect(items.last.sourceId, event.id);
      },
    );

    test('falls back to the parent title for an untitled reminder', () async {
      final event = await service.createEvent(
        title: 'Dentist',
        startAt: base.add(const Duration(hours: 2)),
        endAt: base.add(const Duration(hours: 3)),
      );
      await service.createReminder(triggerAt: base, eventId: event.id);

      final items = await service.getUpcoming();

      expect(items.first.title, 'Dentist');
      expect(items.first.subtitle, 'Dentist');
    });

    test('excludes delivered, deleted and out-of-range reminders', () async {
      final delivered = await service.createReminder(
        title: 'Delivered',
        triggerAt: base,
      );
      await database.reminderDao.markDelivered(delivered.id, deliveredAt: now);
      final deleted = await service.createReminder(
        title: 'Deleted',
        triggerAt: base,
      );
      await service.deleteReminder(deleted.id);
      await service.createReminder(
        title: 'At end',
        triggerAt: base.add(const Duration(hours: 1)),
      );
      await service.createReminder(title: 'Inside', triggerAt: base);

      final items = await service.getUpcoming(
        from: base,
        to: base.add(const Duration(hours: 1)),
      );

      expect(items.map((item) => item.title), ['Inside']);
    });

    test('skips a restored reminder whose parent is still deleted', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final reminder = await service.createReminder(
        triggerAt: base,
        eventId: event.id,
      );
      await service.deleteEvent(event.id);
      await service.restoreReminder(reminder.id);

      final items = await service.getUpcoming();

      expect(items, isEmpty);
    });

    test('includes only dated, open, active todos', () async {
      await service.createTodo(title: 'Undated');
      await service.createTodo(title: 'Dated', dueAt: base);
      final done = await service.createTodo(
        title: 'Done',
        dueAt: base.add(const Duration(minutes: 1)),
      );
      await service.completeTodo(done.id);
      final deleted = await service.createTodo(
        title: 'Deleted',
        dueAt: base.add(const Duration(minutes: 2)),
      );
      await service.deleteTodo(deleted.id);

      final items = await service.getUpcoming();

      expect(items.map((item) => item.title), ['Dated']);
      expect(items.single.kind, UpcomingKind.todo);
      expect(items.single.at, base);
      expect(items.single.key, 'todo:${items.single.sourceId}');
    });

    test('excludes deleted events and includes restored ones', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );

      await service.deleteEvent(event.id);
      expect(await service.getUpcoming(), isEmpty);

      await service.restoreEvent(event.id);
      expect(await service.getUpcoming(), hasLength(1));
    });

    test('keeps the 09:00 wall clock across spring forward', () async {
      final newYork = tz.getLocation('America/New_York');
      final time = SchedulingTime(zone: newYork);
      service = SchedulingService(
        events: database.scheduleEventDao,
        reminders: database.reminderDao,
        todos: database.todoItemDao,
        time: time,
        clock: () => now,
      );
      await service.createEvent(
        title: 'Daily',
        startAt: time.localDate(2026, 3, 6, 9, 0),
        endAt: time.localDate(2026, 3, 6, 10, 0),
        recurrenceRule: 'FREQ=DAILY',
      );

      final items = await service.getUpcoming(
        from: time.localDate(2026, 3, 6, 0, 0),
        to: time.localDate(2026, 3, 10, 0, 0),
      );

      final local = [
        for (final item in items) tz.TZDateTime.from(item.at, newYork),
      ];
      expect(local.map((value) => value.day), [6, 7, 8, 9]);
      expect(local.map((value) => value.hour), [9, 9, 9, 9]);
    });
  });
}
