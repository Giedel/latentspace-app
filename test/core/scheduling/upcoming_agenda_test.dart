import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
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
    test('returns an empty list for an empty database', () async {
      expect(await service.getUpcoming(), isEmpty);
    });

    test('includes a non-recurring event with a stable key', () async {
      final event = await service.createEvent(
        title: 'Dentist',
        startAt: base,
        endAt: base.add(const Duration(hours: 1)),
      );

      final items = await service.getUpcoming();

      expect(items, hasLength(1));
      final item = items.single;
      expect(item.kind, UpcomingKind.event);
      expect(item.sourceId, event.id);
      expect(item.title, 'Dentist');
      expect(item.subtitle, isNull);
      expect(item.at, base);
      expect(item.endAt, base.add(const Duration(hours: 1)));
      expect(item.key, 'event:${event.id}:${base.toIso8601String()}');
    });

    test('uses the injected clock when from is omitted', () async {
      await service.createEvent(
        title: 'Past',
        startAt: now.subtract(const Duration(hours: 1)),
        endAt: now,
      );
      await service.createEvent(
        title: 'Future',
        startAt: now.add(const Duration(hours: 1)),
        endAt: now.add(const Duration(hours: 2)),
      );

      final items = await service.getUpcoming();

      expect(items.map((item) => item.title), ['Future']);
    });

    test('uses the half-open range for non-recurring events', () async {
      final from = base;
      final to = base.add(const Duration(hours: 2));
      await service.createEvent(
        title: 'Before',
        startAt: from.subtract(const Duration(minutes: 1)),
        endAt: from,
      );
      await service.createEvent(
        title: 'Inside',
        startAt: from.add(const Duration(minutes: 1)),
        endAt: to,
      );
      await service.createEvent(
        title: 'At end',
        startAt: to,
        endAt: to.add(const Duration(hours: 1)),
      );
      await service.createEvent(
        title: 'At start',
        startAt: from,
        endAt: from.add(const Duration(minutes: 5)),
      );

      final items = await service.getUpcoming(from: from, to: to);

      expect(items.map((item) => item.title), ['At start', 'Inside']);
    });

    test('includes an event that started before from but is in '
        'progress', () async {
      final start = base.subtract(const Duration(minutes: 30));
      await service.createEvent(
        title: 'Overlapping',
        startAt: start,
        endAt: base.add(const Duration(hours: 1)),
      );

      final items = await service.getUpcoming(from: base);

      expect(items.map((item) => item.title), ['Overlapping']);
      expect(items.single.at, start);
    });

    test('excludes a finished event', () async {
      await service.createEvent(
        title: 'Finished',
        startAt: base.subtract(const Duration(hours: 2)),
        endAt: base.subtract(const Duration(minutes: 1)),
      );

      final items = await service.getUpcoming(from: base);

      expect(items, isEmpty);
    });

    test('includes a future event', () async {
      await service.createEvent(
        title: 'Future',
        startAt: base.add(const Duration(minutes: 30)),
        endAt: base.add(const Duration(hours: 1)),
      );

      final items = await service.getUpcoming(from: base);

      expect(items.map((item) => item.title), ['Future']);
    });

    test('includes an in-progress occurrence of a recurring event', () async {
      await service.createEvent(
        title: 'Daily',
        startAt: base.subtract(const Duration(hours: 1)),
        endAt: base.add(const Duration(minutes: 30)),
        recurrenceRule: 'FREQ=DAILY',
      );

      final items = await service.getUpcoming(
        from: base,
        to: base.add(const Duration(hours: 2)),
      );

      expect(items.map((item) => item.title), ['Daily']);
      expect(items.single.at, base.subtract(const Duration(hours: 1)));
    });

    test('expands a recurring series into distinct occurrences', () async {
      final event = await service.createEvent(
        title: 'Weekly',
        startAt: DateTime.utc(2025, 12, 29, 9),
        endAt: DateTime.utc(2025, 12, 29, 10),
        recurrenceRule: 'FREQ=WEEKLY',
      );

      final items = await service.getUpcoming(
        from: DateTime.utc(2026, 1, 1),
        to: DateTime.utc(2026, 1, 15),
      );

      expect(items.map((item) => item.at), [
        DateTime.utc(2026, 1, 5, 9),
        DateTime.utc(2026, 1, 12, 9),
      ]);
      expect(items.every((item) => item.kind == UpcomingKind.event), isTrue);
      expect(items.every((item) => item.sourceId == event.id), isTrue);
      expect(
        items.map((item) => item.endAt!.difference(item.at)),
        everyElement(const Duration(hours: 1)),
      );
      expect(items.map((item) => item.key).toSet(), hasLength(items.length));
      final again = await service.getUpcoming(
        from: DateTime.utc(2026, 1, 1),
        to: DateTime.utc(2026, 1, 15),
      );
      expect(again.map((item) => item.key), items.map((item) => item.key));
    });

    test('gives plain times, so toLocal follows the device', () async {
      await service.createEvent(
        title: 'Stand-up',
        startAt: base,
        endAt: base.add(const Duration(minutes: 15)),
        recurrenceRule: 'FREQ=DAILY',
      );

      for (final item in await service.getUpcoming()) {
        expect(item.at, isNot(isA<tz.TZDateTime>()));
        expect(item.endAt, isNot(isA<tz.TZDateTime>()));
      }
    });

    test('a calendar range is not cut off', () async {
      for (var i = 0; i < 4; i++) {
        await service.createEvent(
          title: 'Daily $i',
          startAt: base,
          endAt: base.add(const Duration(minutes: 15)),
          recurrenceRule: 'FREQ=DAILY',
        );
      }

      final to = base.add(const Duration(days: 60));
      expect(await service.getCalendar(base, to), hasLength(240));
      expect(
        await service.getUpcoming(from: base, to: to, limit: 200),
        hasLength(200),
      );
    });

    test('respects a recurrence COUNT', () async {
      await service.createEvent(
        title: 'Twice',
        startAt: DateTime.utc(2025, 12, 29, 9),
        endAt: DateTime.utc(2025, 12, 29, 10),
        recurrenceRule: 'FREQ=WEEKLY;COUNT=2',
      );

      final items = await service.getUpcoming(
        from: DateTime.utc(2026, 1, 1),
        to: DateTime.utc(2026, 2, 1),
      );

      expect(items.map((item) => item.at), [DateTime.utc(2026, 1, 5, 9)]);
    });

    test('clamps the horizon to 90 days', () async {
      await service.createEvent(
        title: 'Inside horizon',
        startAt: now.add(const Duration(days: 89)),
        endAt: now.add(const Duration(days: 89)),
      );
      await service.createEvent(
        title: 'Beyond horizon',
        startAt: now.add(const Duration(days: 91)),
        endAt: now.add(const Duration(days: 91)),
      );

      final defaultItems = await service.getUpcoming();
      expect(defaultItems.map((item) => item.title), ['Inside horizon']);

      final wideItems = await service.getUpcoming(
        to: now.add(const Duration(days: 200)),
      );
      expect(wideItems.map((item) => item.title), ['Inside horizon']);
    });

    test('returns empty when the range is empty or reversed', () async {
      await service.createEvent(title: 'Event', startAt: base, endAt: base);

      expect(await service.getUpcoming(from: base, to: base), isEmpty);
      expect(
        await service.getUpcoming(
          from: base,
          to: base.subtract(const Duration(hours: 1)),
        ),
        isEmpty,
      );
    });
  });
}
