import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:latentspace/features/planner/utils/planner_display.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  group('plannerDayLabel', () {
    final now = DateTime(2026, 12, 22, 10);

    test('names today and tomorrow', () {
      expect(plannerDayLabel(DateTime(2026, 12, 22), now: now), 'Today');
      expect(plannerDayLabel(DateTime(2026, 12, 23), now: now), 'Tomorrow');
    });

    test('names yesterday', () {
      expect(plannerDayLabel(DateTime(2026, 12, 21), now: now), 'Yesterday');
    });

    test('rolls over month and year boundaries by calendar day', () {
      final newYearsEve = DateTime(2026, 12, 31, 23, 30);
      expect(
        plannerDayLabel(DateTime(2027, 1, 1), now: newYearsEve),
        'Tomorrow',
      );
      expect(
        plannerDayLabel(DateTime(2026, 12, 30), now: newYearsEve),
        'Yesterday',
      );
    });

    test('names a nearby day with weekday, day and month', () {
      expect(plannerDayLabel(DateTime(2026, 12, 24), now: now), 'Thu 24 Dec');
    });

    test('adds the year for another year', () {
      expect(plannerDayLabel(DateTime(2027, 1, 2), now: now), 'Sat 2 Jan 2027');
    });

    group('in a DST time zone', () {
      setUpAll(tzdata.initializeTimeZones);
      tearDown(() => tz.setLocalLocation(tz.UTC));

      test('tomorrow is a calendar day, not 24 hours', () {
        // 2026-11-01 in New York lasts 25 hours (EDT -> EST), so adding one
        // day as a duration lands back on the same date.
        tz.setLocalLocation(tz.getLocation('America/New_York'));
        final now = tz.TZDateTime(tz.local, 2026, 11, 1, 0, 30);
        final tomorrow = tz.TZDateTime(tz.local, 2026, 11, 2, 0, 30);
        final yesterday = tz.TZDateTime(tz.local, 2026, 10, 31, 0, 30);

        expect(plannerDayLabel(tomorrow, now: now), 'Tomorrow');
        expect(plannerDayLabel(yesterday, now: now), 'Yesterday');
      });
    });
  });

  group('time labels', () {
    test('formats a 24-hour clock time', () {
      expect(plannerTimeLabel(DateTime(2026, 12, 22, 9, 5)), '09:05');
      expect(plannerTimeLabel(DateTime(2026, 12, 22, 18, 0)), '18:00');
    });

    test('honors a 12-hour clock preference', () {
      expect(
        plannerTimeLabel(DateTime(2026, 12, 22, 0, 5), use24HourFormat: false),
        '12:05 AM',
      );
      expect(
        plannerTimeLabel(DateTime(2026, 12, 22, 12, 0), use24HourFormat: false),
        '12:00 PM',
      );
      expect(
        plannerTimeLabel(
          DateTime(2026, 12, 22, 18, 30),
          use24HourFormat: false,
        ),
        '6:30 PM',
      );
    });

    test('formats a full date and time label', () {
      expect(
        plannerDateTimeLabel(DateTime(2026, 12, 22, 9, 5)),
        'Tue 22 Dec · 09:05',
      );
      expect(
        plannerDateTimeLabel(
          DateTime(2026, 12, 22, 18, 5),
          use24HourFormat: false,
        ),
        'Tue 22 Dec · 6:05 PM',
      );
    });

    test('formats an event range, or just the start without an end', () {
      expect(
        plannerTimeRangeLabel(
          DateTime(2026, 12, 22, 9),
          DateTime(2026, 12, 22, 10, 30),
        ),
        '09:00 – 10:30',
      );
      expect(plannerTimeRangeLabel(DateTime(2026, 12, 22, 9), null), '09:00');
    });
  });

  group('plannerEventRangeError', () {
    test('accepts an empty or ordered range', () {
      expect(plannerEventRangeError(null, null), isNull);
      expect(
        plannerEventRangeError(
          DateTime(2026, 12, 22, 9),
          DateTime(2026, 12, 22, 9),
        ),
        isNull,
      );
      expect(
        plannerEventRangeError(
          DateTime(2026, 12, 22, 9),
          DateTime(2026, 12, 22, 10),
        ),
        isNull,
      );
    });

    test('rejects an end before the start', () {
      expect(
        plannerEventRangeError(
          DateTime(2026, 12, 22, 10),
          DateTime(2026, 12, 22, 9),
        ),
        'The end must not be before the start.',
      );
    });
  });

  group('filter matching', () {
    test('all keeps every kind', () {
      for (final kind in UpcomingKind.values) {
        expect(PlannerFilter.all.matches(kind), isTrue);
      }
    });

    test('a specific filter keeps only its kind', () {
      expect(PlannerFilter.events.matches(UpcomingKind.event), isTrue);
      expect(PlannerFilter.events.matches(UpcomingKind.reminder), isFalse);
      expect(PlannerFilter.reminders.matches(UpcomingKind.reminder), isTrue);
      expect(PlannerFilter.reminders.matches(UpcomingKind.todo), isFalse);
      expect(PlannerFilter.todos.matches(UpcomingKind.todo), isTrue);
      expect(PlannerFilter.todos.matches(UpcomingKind.event), isFalse);
    });
  });
}
