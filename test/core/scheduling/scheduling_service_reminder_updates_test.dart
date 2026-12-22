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

  group('updateReminder', () {
    test('updates title, trigger and updatedAt', () async {
      final created = await service.createReminder(
        title: 'Old',
        triggerAt: base,
      );
      now = now.add(const Duration(hours: 1));

      final updated = await service.updateReminder(
        created.id,
        title: ' New ',
        triggerAt: base.add(const Duration(hours: 2)),
      );

      expect(updated.title, 'New');
      expect(updated.triggerAt, base.add(const Duration(hours: 2)));
      expect(updated.updatedAt, now);
    });

    test('links an existing reminder to an event', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );

      final updated = await service.updateReminder(
        created.id,
        eventId: event.id,
      );

      expect(updated.eventId, event.id);
    });

    test('rejects a link to a deleted parent', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      await service.deleteEvent(event.id);
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );

      await expectLater(
        service.updateReminder(created.id, eventId: event.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects a second parent', () async {
      final event = await service.createEvent(
        title: 'Event',
        startAt: base,
        endAt: base,
      );
      final todo = await service.createTodo(title: 'Todo');
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
        eventId: event.id,
      );

      await expectLater(
        service.updateReminder(created.id, todoId: todo.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an unknown id', () async {
      await expectLater(
        service.updateReminder('missing', title: 'New'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an already-deleted reminder', () async {
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );
      await service.deleteReminder(created.id);

      await expectLater(
        service.updateReminder(created.id, title: 'New'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('deleteReminder and restoreReminder', () {
    test('soft deletes and restores a reminder', () async {
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );

      await service.deleteReminder(created.id);
      expect(
        (await database.reminderDao.findById(created.id))!.deletedAt,
        now,
      );

      now = now.add(const Duration(days: 1));
      await service.restoreReminder(created.id);

      final restored = await service.getReminder(created.id);
      expect(restored!.deletedAt, isNull);
      expect(restored.updatedAt, now);
    });

    test('deleting twice throws the documented not-found error', () async {
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );
      await service.deleteReminder(created.id);

      await expectLater(
        service.deleteReminder(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('restoring an active reminder throws', () async {
      final created = await service.createReminder(
        title: 'Call',
        triggerAt: base,
      );

      await expectLater(
        service.restoreReminder(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });
}
