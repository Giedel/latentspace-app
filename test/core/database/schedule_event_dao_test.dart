import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/schedule_event_dao.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ScheduleEventDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() {
    database = createTestDatabase();
    dao = database.scheduleEventDao;
  });

  tearDown(() async {
    await database.close();
  });

  Future<ScheduleEvent> insertEvent({
    String id = 'event-1',
    String title = 'Standup',
    String? description,
    String? location,
    DateTime? startAt,
    DateTime? endAt,
    String? recurrenceRule,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final start = startAt ?? base;
    final created = createdAt ?? base;
    await dao.insertEvent(
      ScheduleEventsCompanion.insert(
        id: id,
        title: title,
        description: Value(description),
        location: Value(location),
        startAt: start,
        endAt: endAt ?? start.add(const Duration(hours: 1)),
        recurrenceRule: Value(recurrenceRule),
        createdAt: created,
        updatedAt: updatedAt ?? created,
        deletedAt: Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads an event', () async {
      final event = await insertEvent(
        title: 'Dentist',
        description: 'Bring insurance card',
        location: 'Clinic',
      );

      expect(event.id, 'event-1');
      expect(event.title, 'Dentist');
      expect(event.description, 'Bring insurance card');
      expect(event.location, 'Clinic');
      expect(event.startAt, base);
      expect(event.endAt, base.add(const Duration(hours: 1)));
      expect(event.recurrenceRule, isNull);
      expect(event.deletedAt, isNull);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('stores instants as UTC epoch milliseconds', () async {
      final local = DateTime(2026, 3, 1, 10, 30);
      await insertEvent(
        id: 'event-1',
        startAt: local,
        endAt: local.add(const Duration(hours: 2)),
      );

      final row = await database
          .customSelect(
            'SELECT start_at, end_at FROM schedule_events WHERE id = ?',
            variables: [Variable.withString('event-1')],
          )
          .getSingle();

      expect(row.data['start_at'], local.toUtc().millisecondsSinceEpoch);
      expect(
        row.data['end_at'],
        local.toUtc().add(const Duration(hours: 2)).millisecondsSinceEpoch,
      );

      final event = await dao.findById('event-1');
      expect(event!.startAt.isUtc, isTrue);
      expect(event.startAt.millisecondsSinceEpoch, row.data['start_at']);
    });

    test('rejects an event that ends before it starts', () async {
      await expectLater(
        dao.insertEvent(
          ScheduleEventsCompanion.insert(
            id: 'bad',
            title: 'Bad range',
            startAt: base,
            endAt: base.subtract(const Duration(minutes: 1)),
            createdAt: base,
            updatedAt: base,
          ),
        ),
        throwsA(isA<Exception>()),
      );
      expect(await dao.findById('bad'), isNull);
    });

    test('allows a zero-length event', () async {
      final event = await insertEvent(id: 'zero', endAt: base);

      expect(event.startAt, event.endAt);
    });
  });

  group('listing', () {
    test('lists active events soonest first', () async {
      await insertEvent(
        id: 'later',
        startAt: base.add(const Duration(days: 1)),
      );
      await insertEvent(id: 'soon', startAt: base);
      await insertEvent(
        id: 'deleted',
        startAt: base.subtract(const Duration(days: 1)),
        deletedAt: base,
      );

      final events = await dao.getActiveEvents();

      expect(events.map((event) => event.id), ['soon', 'later']);
    });

    test('orders events with equal start times by id', () async {
      await insertEvent(id: 'b', startAt: base);
      await insertEvent(id: 'a', startAt: base);

      final events = await dao.getActiveEvents();

      expect(events.map((event) => event.id), ['a', 'b']);
    });

    test('lists upcoming events at or after the given instant', () async {
      await insertEvent(
        id: 'past',
        startAt: base.subtract(const Duration(days: 1)),
      );
      await insertEvent(id: 'now', startAt: base);
      await insertEvent(
        id: 'future',
        startAt: base.add(const Duration(days: 1)),
      );

      final events = await dao.getUpcomingEvents(base);

      expect(events.map((event) => event.id), ['now', 'future']);
    });

    test('lists events overlapping a half-open range', () async {
      await insertEvent(
        id: 'before',
        startAt: base.subtract(const Duration(hours: 3)),
        endAt: base.subtract(const Duration(hours: 2)),
      );
      await insertEvent(
        id: 'overlaps-start',
        startAt: base.subtract(const Duration(hours: 1)),
        endAt: base.add(const Duration(hours: 1)),
      );
      await insertEvent(
        id: 'inside',
        startAt: base.add(const Duration(hours: 1)),
        endAt: base.add(const Duration(hours: 2)),
      );
      await insertEvent(
        id: 'ends-exactly-at-start',
        startAt: base.subtract(const Duration(hours: 1)),
        endAt: base,
      );
      await insertEvent(
        id: 'starts-exactly-at-end',
        startAt: base.add(const Duration(hours: 2)),
        endAt: base.add(const Duration(hours: 3)),
      );

      final events = await dao.getEventsInRange(
        base,
        base.add(const Duration(hours: 2)),
      );

      expect(events.map((event) => event.id), ['overlaps-start', 'inside']);
    });

    test('lists agenda events including in-progress ones', () async {
      await insertEvent(
        id: 'finished',
        startAt: base.subtract(const Duration(hours: 2)),
        endAt: base.subtract(const Duration(hours: 1)),
      );
      await insertEvent(
        id: 'in-progress',
        startAt: base.subtract(const Duration(hours: 1)),
        endAt: base.add(const Duration(hours: 1)),
      );
      await insertEvent(
        id: 'future',
        startAt: base.add(const Duration(hours: 1)),
      );
      await insertEvent(
        id: 'beyond',
        startAt: base.add(const Duration(days: 2)),
        endAt: base.add(const Duration(days: 2, hours: 1)),
      );

      final events = await dao.getAgendaEvents(
        base,
        base.add(const Duration(hours: 2)),
      );

      expect(events.map((event) => event.id), ['in-progress', 'future']);
    });

    test('lists recurring events only', () async {
      await insertEvent(id: 'once');
      await insertEvent(id: 'weekly', recurrenceRule: 'FREQ=WEEKLY;BYDAY=MO');

      final events = await dao.getRecurringEvents();

      expect(events.map((event) => event.id), ['weekly']);
      expect(events.single.recurrenceRule, 'FREQ=WEEKLY;BYDAY=MO');
    });

    test('lists deleted events only, newest deletion first', () async {
      await insertEvent(id: 'active');
      await insertEvent(
        id: 'old-delete',
        deletedAt: base.add(const Duration(days: 1)),
      );
      await insertEvent(
        id: 'new-delete',
        deletedAt: base.add(const Duration(days: 2)),
      );

      final events = await dao.getDeletedEvents();

      expect(events.map((event) => event.id), ['new-delete', 'old-delete']);
    });

    test('respects a list limit', () async {
      await insertEvent(id: 'a', startAt: base);
      await insertEvent(id: 'b', startAt: base.add(const Duration(days: 1)));

      final events = await dao.getActiveEvents(limit: 1);

      expect(events.map((event) => event.id), ['a']);
    });
  });

  group('update', () {
    test('updates fields and updatedAt', () async {
      await insertEvent(title: 'Old');
      final updatedAt = base.add(const Duration(days: 1));

      final rows = await dao.updateEvent(
        'event-1',
        title: const Value('New'),
        description: const Value('Details'),
        location: const Value('Room 4'),
        recurrenceRule: const Value('FREQ=DAILY'),
        updatedAt: updatedAt,
      );

      expect(rows, 1);
      final event = await dao.findById('event-1');
      expect(event!.title, 'New');
      expect(event.description, 'Details');
      expect(event.location, 'Room 4');
      expect(event.recurrenceRule, 'FREQ=DAILY');
      expect(event.updatedAt, updatedAt);
    });

    test('clears optional fields with Value(null)', () async {
      await insertEvent(description: 'Details', location: 'Room 4');

      await dao.updateEvent(
        'event-1',
        description: const Value(null),
        location: const Value(null),
        updatedAt: base,
      );

      final event = await dao.findById('event-1');
      expect(event!.description, isNull);
      expect(event.location, isNull);
    });

    test('updating an unknown id writes nothing', () async {
      final rows = await dao.updateEvent(
        'missing',
        title: const Value('New'),
        updatedAt: base,
      );

      expect(rows, 0);
      expect(await dao.getActiveEvents(), isEmpty);
    });
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertEvent();
      final deletedAt = base.add(const Duration(days: 2));

      final rows = await dao.softDeleteEvent('event-1', deletedAt: deletedAt);

      expect(rows, 1);
      final event = await dao.findById('event-1');
      expect(event, isNotNull);
      expect(event!.deletedAt, deletedAt);
      expect(event.updatedAt, deletedAt);
    });

    test('deleted events disappear from active and upcoming lists', () async {
      await insertEvent(id: 'deleted', deletedAt: base);

      expect(await dao.getActiveEvents(), isEmpty);
      expect(
        await dao.getUpcomingEvents(base.subtract(const Duration(days: 1))),
        isEmpty,
      );
    });

    test('restores a deleted event', () async {
      await insertEvent(deletedAt: base.add(const Duration(days: 1)));
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreEvent('event-1', updatedAt: restoredAt);

      expect(rows, 1);
      final event = await dao.findById('event-1');
      expect(event!.deletedAt, isNull);
      expect(event.updatedAt, restoredAt);
    });

    test('soft deleting an already-deleted event changes nothing', () async {
      final originalDeletedAt = base;
      await insertEvent(
        deletedAt: originalDeletedAt,
        updatedAt: originalDeletedAt,
      );

      final rows = await dao.softDeleteEvent(
        'event-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(rows, 0);
      final event = await dao.findById('event-1');
      expect(event!.deletedAt, originalDeletedAt);
    });

    test('restoring an active event changes nothing', () async {
      await insertEvent();

      final rows = await dao.restoreEvent(
        'event-1',
        updatedAt: base.add(const Duration(days: 3)),
      );

      expect(rows, 0);
      final event = await dao.findById('event-1');
      expect(event!.deletedAt, isNull);
      expect(event.updatedAt, base);
    });
  });
}
