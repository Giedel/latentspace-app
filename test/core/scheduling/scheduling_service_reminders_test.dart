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

  group('createReminder', () {
    test('creates a standalone reminder with a trimmed title', () async {
      final reminder = await service.createReminder(
        title: '  Call mom  ',
        triggerAt: base,
      );

      expect(reminder.id, 'id-1');
      expect(reminder.title, 'Call mom');
      expect(reminder.triggerAt, base);
      expect(reminder.eventId, isNull);
      expect(reminder.todoId, isNull);
      expect(reminder.deliveredAt, isNull);
      expect(reminder.createdAt, now);
      expect(reminder.updatedAt, now);
    });

    test('creates a reminder linked to an event', () async {
      final event = await service.createEvent(
        title: 'Dentist',
        startAt: base,
        endAt: base,
      );

      final reminder = await service.createReminder(
        triggerAt: base.subtract(const Duration(hours: 1)),
        eventId: event.id,
      );

      expect(reminder.eventId, event.id);
      expect(reminder.title, isNull);
    });

    test('creates a reminder linked to a todo', () async {
      final todo = await service.createTodo(title: 'Buy milk');

      final reminder = await service.createReminder(
        triggerAt: base,
        todoId: todo.id,
      );

      expect(reminder.todoId, todo.id);
    });

    test('stores local trigger instants as UTC', () async {
      final local = DateTime(2026, 3, 1, 10, 30);

      final reminder = await service.createReminder(
        title: 'Local',
        triggerAt: local,
      );

      expect(reminder.triggerAt.isUtc, isTrue);
      expect(reminder.triggerAt, local.toUtc());
    });

    test('rejects a reminder without a title and a parent', () async {
      await expectLater(
        service.createReminder(triggerAt: base),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(await database.reminderDao.getPendingReminders(), isEmpty);
    });

    test('rejects a blank title without a parent', () async {
      await expectLater(
        service.createReminder(title: '   ', triggerAt: base),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an oversized title', () async {
      await expectLater(
        service.createReminder(title: 'x' * 201, triggerAt: base),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects both parents at once', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final todo = await service.createTodo(title: 'Todo');

      await expectLater(
        service.createReminder(
          triggerAt: base,
          eventId: event.id,
          todoId: todo.id,
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects a missing event parent', () async {
      await expectLater(
        service.createReminder(triggerAt: base, eventId: 'missing'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects a soft-deleted event parent', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      await service.deleteEvent(event.id);

      await expectLater(
        service.createReminder(triggerAt: base, eventId: event.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects a missing todo parent', () async {
      await expectLater(
        service.createReminder(triggerAt: base, todoId: 'missing'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('getReminder', () {
    test('returns an active reminder', () async {
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );

      expect((await service.getReminder(created.id))?.title, 'Call');
    });

    test('returns null for a missing id', () async {
      expect(await service.getReminder('missing'), isNull);
    });

    test('returns null for a soft-deleted reminder', () async {
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );
      await service.deleteReminder(created.id);

      expect(await service.getReminder(created.id), isNull);
    });
  });

  group('a reminder time that has passed', () {
    final isPast = throwsA(isA<PastReminderException>());

    test('is refused for a new reminder, as is the present moment', () async {
      for (final time in [now.subtract(const Duration(minutes: 1)), now]) {
        await expectLater(
          service.createReminder(title: 'Late', triggerAt: time),
          isPast,
        );
      }
      expect(await database.reminderDao.getPendingReminders(), isEmpty);
    });

    test('is refused when moving a reminder', () async {
      final reminder = await service.createReminder(
        title: 'Later',
        triggerAt: now.add(const Duration(hours: 1)),
      );

      await expectLater(
        service.updateReminder(
          reminder.id,
          triggerAt: now.subtract(const Duration(hours: 1)),
        ),
        isPast,
      );
      expect(
        (await service.getReminder(reminder.id))!.triggerAt,
        reminder.triggerAt,
      );
    });

    test('does not stop an old reminder from being renamed', () async {
      final trigger = now.add(const Duration(minutes: 1));
      final reminder = await service.createReminder(
        title: 'Old',
        triggerAt: trigger,
      );
      now = now.add(const Duration(days: 1));

      final renamed = await service.updateReminder(
        reminder.id,
        title: 'Renamed',
        triggerAt: trigger,
      );

      expect(renamed.title, 'Renamed');
      expect(renamed.triggerAt, trigger);
    });
  });
}
