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

  group('createEvent', () {
    test('creates a trimmed event with injected id and clock', () async {
      final event = await service.createEvent(
        title: '  Standup  ',
        description: 'Daily sync',
        location: 'Room 1',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
      );

      expect(event.id, 'id-1');
      expect(event.title, 'Standup');
      expect(event.description, 'Daily sync');
      expect(event.location, 'Room 1');
      expect(event.startAt, base);
      expect(event.endAt, base.add(const Duration(hours: 1)));
      expect(event.createdAt, now);
      expect(event.updatedAt, now);
      expect(event.deletedAt, isNull);
    });

    test('rejects an empty title', () async {
      await expectLater(
        service.createEvent(
          title: '   ',
          startAt: base,
          endAt: base,
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('rejects a title longer than 200 characters', () async {
      await expectLater(
        service.createEvent(
          title: 'x' * 201,
          startAt: base,
          endAt: base,
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('accepts a title of exactly 200 characters', () async {
      final event = await service.createEvent(
        title: 'x' * 200,
        startAt: base,
        endAt: base,
      );

      expect(event.title.length, 200);
    });

    test('rejects an event that ends before it starts', () async {
      await expectLater(
        service.createEvent(
          title: 'Backwards',
          startAt: base,
          endAt: base.subtract(const Duration(minutes: 1)),
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('allows a zero-length event', () async {
      final event = await service.createEvent(
        title: 'Instant',
        startAt: base,
        endAt: base,
      );

      expect(event.startAt, event.endAt);
    });

    test('rejects an unsupported recurrence rule', () async {
      await expectLater(
        service.createEvent(
          title: 'Yearly',
          startAt: base,
          endAt: base,
          recurrenceRule: 'FREQ=YEARLY',
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('accepts a supported recurrence rule', () async {
      final event = await service.createEvent(
        title: 'Weekly',
        startAt: base,
        endAt: base,
        recurrenceRule: 'FREQ=WEEKLY;BYDAY=MO',
      );

      expect(event.recurrenceRule, 'FREQ=WEEKLY;BYDAY=MO');
    });

    test('stores local instants as UTC', () async {
      final local = DateTime(2026, 3, 1, 10, 30);

      final event = await service.createEvent(
        title: 'Local input',
        startAt: local,
        endAt: local.add(const Duration(hours: 2)),
      );

      expect(event.startAt.isUtc, isTrue);
      expect(event.endAt.isUtc, isTrue);
      expect(event.startAt, local.toUtc());
      expect(event.endAt, local.toUtc().add(const Duration(hours: 2)));
    });
  });

  group('getEvent', () {
    test('returns an active event', () async {
      final created = await service.createEvent(
        title: 'Dentist',
        startAt: base,
        endAt: base,
      );

      final found = await service.getEvent(created.id);

      expect(found?.id, created.id);
      expect(found?.title, 'Dentist');
    });

    test('returns null for a missing id', () async {
      expect(await service.getEvent('missing'), isNull);
    });

    test('returns null for a soft-deleted event', () async {
      final created = await service.createEvent(
        title: 'Gone',
        startAt: base,
        endAt: base,
      );
      await service.deleteEvent(created.id);

      expect(await service.getEvent(created.id), isNull);
    });
  });

  group('listActiveEvents', () {
    test('lists active events soonest first and hides deleted ones', () async {
      await service.createEvent(
        title: 'Later',
        startAt: base.add(const Duration(days: 1)),
        endAt: base.add(const Duration(days: 1)),
      );
      await service.createEvent(
        title: 'Soon',
        startAt: base,
        endAt: base,
      );
      final deleted = await service.createEvent(
        title: 'Deleted',
        startAt: base.subtract(const Duration(days: 1)),
        endAt: base.subtract(const Duration(days: 1)),
      );
      await service.deleteEvent(deleted.id);

      final events = await service.listActiveEvents();

      expect(events.map((event) => event.title), ['Soon', 'Later']);
    });

    test('rejects a non-positive limit', () async {
      await expectLater(
        service.listActiveEvents(limit: 0),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an oversized limit', () async {
      await expectLater(
        service.listActiveEvents(limit: 201),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });
}
