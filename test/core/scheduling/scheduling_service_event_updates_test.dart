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

  group('updateEvent', () {
    test('updates provided fields and updatedAt', () async {
      final created = await service.createEvent(
        title: 'Old',
        description: 'Old description',
        location: 'Old room',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
      );
      now = now.add(const Duration(days: 1));

      final updated = await service.updateEvent(
        created.id,
        title: '  New  ',
        description: 'New description',
        location: 'New room',
        startAt: base.add(const Duration(hours: 2)),
        endAt: base.add(const Duration(hours: 3)),
        recurrenceRule: 'FREQ=DAILY',
      );

      expect(updated.title, 'New');
      expect(updated.description, 'New description');
      expect(updated.location, 'New room');
      expect(updated.startAt, base.add(const Duration(hours: 2)));
      expect(updated.endAt, base.add(const Duration(hours: 3)));
      expect(updated.recurrenceRule, 'FREQ=DAILY');
      expect(updated.createdAt, DateTime.utc(2025, 12, 31, 12));
      expect(updated.updatedAt, now);
    });

    test('leaves omitted fields unchanged', () async {
      final created = await service.createEvent(
        title: 'Keep',
        description: 'Keep me',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
      );

      final updated = await service.updateEvent(created.id, title: 'Renamed');

      expect(updated.title, 'Renamed');
      expect(updated.description, 'Keep me');
      expect(updated.startAt, base);
      expect(updated.endAt, base.add(const Duration(hours: 1)));
    });

    test('moving only the start keeps the length', () async {
      final created = await service.createEvent(
        title: 'Dentist',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
      );
      final updated = await service.updateEvent(
        created.id,
        startAt: base.add(const Duration(hours: 6)),
      );
      expect(updated.startAt, base.add(const Duration(hours: 6)));
      expect(updated.endAt, base.add(const Duration(hours: 7)));
    });

    test('rejects an update that would end before the start', () async {
      final created = await service.createEvent(
        title: 'Valid',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
      );

      await expectLater(
        service.updateEvent(
          created.id,
          endAt: base.subtract(const Duration(minutes: 1)),
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(
        (await service.getEvent(created.id))!.endAt,
        base.add(const Duration(hours: 1)),
      );
    });

    test('rejects an empty title', () async {
      final created = await service.createEvent(
        title: 'Valid',
        startAt: base,
        endAt: base,
      );

      await expectLater(
        service.updateEvent(created.id, title: '   '),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an unsupported recurrence rule', () async {
      final created = await service.createEvent(
        title: 'Valid',
        startAt: base,
        endAt: base,
      );

      await expectLater(
        service.updateEvent(created.id, recurrenceRule: 'FREQ=YEARLY'),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect((await service.getEvent(created.id))!.recurrenceRule, isNull);
    });

    test('rejects an unknown id', () async {
      await expectLater(
        service.updateEvent('missing', title: 'New'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('rejects an already-deleted event', () async {
      final created = await service.createEvent(
        title: 'Gone',
        startAt: base,
        endAt: base,
      );
      await service.deleteEvent(created.id);

      await expectLater(
        service.updateEvent(created.id, title: 'New'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });

  group('deleteEvent and restoreEvent', () {
    test('soft deletes an event', () async {
      final created = await service.createEvent(
        title: 'Delete me',
        startAt: base,
        endAt: base,
      );
      now = now.add(const Duration(hours: 1));

      await service.deleteEvent(created.id);

      final row = await database.scheduleEventDao.findById(created.id);
      expect(row!.deletedAt, now);
      expect(row.updatedAt, now);
      expect(await service.getEvent(created.id), isNull);
    });

    test('deleting twice throws the documented not-found error', () async {
      final created = await service.createEvent(
        title: 'Delete me',
        startAt: base,
        endAt: base,
      );
      await service.deleteEvent(created.id);

      await expectLater(
        service.deleteEvent(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('deleting an unknown id throws', () async {
      await expectLater(
        service.deleteEvent('missing'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('restores a deleted event', () async {
      final created = await service.createEvent(
        title: 'Restore me',
        startAt: base,
        endAt: base,
      );
      await service.deleteEvent(created.id);
      now = now.add(const Duration(days: 1));

      await service.restoreEvent(created.id);

      final restored = await service.getEvent(created.id);
      expect(restored, isNotNull);
      expect(restored!.deletedAt, isNull);
      expect(restored.updatedAt, now);
    });

    test('restoring an active event throws', () async {
      final created = await service.createEvent(
        title: 'Active',
        startAt: base,
        endAt: base,
      );

      await expectLater(
        service.restoreEvent(created.id),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('restoring an unknown id throws', () async {
      await expectLater(
        service.restoreEvent('missing'),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });
}
