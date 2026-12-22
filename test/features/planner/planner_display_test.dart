import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:latentspace/features/planner/utils/planner_display.dart';

void main() {
  group('plannerDayLabel', () {
    final now = DateTime(2026, 12, 22, 10);

    test('names today and tomorrow', () {
      expect(plannerDayLabel(DateTime(2026, 12, 22), now: now), 'Today');
      expect(plannerDayLabel(DateTime(2026, 12, 23), now: now), 'Tomorrow');
    });

    test('names a nearby day with weekday, day and month', () {
      expect(plannerDayLabel(DateTime(2026, 12, 24), now: now), 'Thu 24 Dec');
    });

    test('adds the year for another year', () {
      expect(plannerDayLabel(DateTime(2027, 1, 2), now: now), 'Sat 2 Jan 2027');
    });
  });

  group('time labels', () {
    test('formats a 24-hour clock time', () {
      expect(plannerTimeLabel(DateTime(2026, 12, 22, 9, 5)), '09:05');
      expect(plannerTimeLabel(DateTime(2026, 12, 22, 18, 0)), '18:00');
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
