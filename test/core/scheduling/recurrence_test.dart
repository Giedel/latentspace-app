import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/recurrence.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';
import 'package:latentspace/core/scheduling/scheduling_time.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  late tz.Location newYork;
  late SchedulingTime time;

  setUpAll(() {
    tzdata.initializeTimeZones();
    newYork = tz.getLocation('America/New_York');
  });

  setUp(() {
    time = SchedulingTime(zone: newYork);
  });

  List<int> localDays(List<DateTime> values) => [
    for (final value in values) tz.TZDateTime.from(value, newYork).day,
  ];

  List<int> localHours(List<DateTime> values) => [
    for (final value in values) tz.TZDateTime.from(value, newYork).hour,
  ];

  List<int> localSeconds(List<DateTime> values) => [
    for (final value in values) tz.TZDateTime.from(value, newYork).second,
  ];

  group('SchedulingValidationException', () {
    test('is an Exception whose toString is exactly its message', () {
      const error = SchedulingValidationException(
        'Unsupported recurrence rule',
      );

      expect(error, isA<Exception>());
      expect(error.message, 'Unsupported recurrence rule');
      expect(error.toString(), 'Unsupported recurrence rule');
    });
  });

  group('RecurrenceRule', () {
    test('parses a minimal daily rule with defaults', () {
      final rule = RecurrenceRule.parse('FREQ=DAILY');

      expect(rule.frequency, RecurrenceFrequency.daily);
      expect(rule.interval, 1);
      expect(rule.count, isNull);
      expect(rule.untilUtc, isNull);
      expect(rule.byWeekday, isNull);
    });

    test('parses weekly interval and byWeekday', () {
      final rule = RecurrenceRule.parse(
        'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE,FR',
      );

      expect(rule.frequency, RecurrenceFrequency.weekly);
      expect(rule.interval, 2);
      expect(rule.byWeekday, {
        DateTime.monday,
        DateTime.wednesday,
        DateTime.friday,
      });
    });

    test('is case-insensitive', () {
      final rule = RecurrenceRule.parse('freq=monthly;count=3');

      expect(rule.frequency, RecurrenceFrequency.monthly);
      expect(rule.count, 3);
    });

    test('parses UNTIL as a UTC instant', () {
      final rule = RecurrenceRule.parse(
        'FREQ=DAILY;UNTIL=2026-01-31T09:00:00Z',
      );

      expect(rule.untilUtc, DateTime.utc(2026, 1, 31, 9));
      expect(rule.untilUtc!.isUtc, isTrue);
    });

    test('parses the iCalendar basic UNTIL form', () {
      final rule = RecurrenceRule.parse('FREQ=DAILY;UNTIL=20260131T090000Z');

      expect(rule.untilUtc, DateTime.utc(2026, 1, 31, 9));
    });

    test('returns an unmodifiable byWeekday set', () {
      final rule = RecurrenceRule.parse('FREQ=WEEKLY;BYDAY=MO');

      expect(
        () => rule.byWeekday!.add(DateTime.tuesday),
        throwsUnsupportedError,
      );
    });

    final invalidRules = <String, String>{
      'empty rule': '',
      'missing FREQ': 'INTERVAL=2',
      'unsupported FREQ': 'FREQ=YEARLY',
      'unsupported part': 'FREQ=DAILY;BYMONTHDAY=1',
      'invalid BYDAY token': 'FREQ=WEEKLY;BYDAY=XX',
      'zero COUNT': 'FREQ=DAILY;COUNT=0',
      'zero INTERVAL': 'FREQ=DAILY;INTERVAL=0',
      'negative COUNT': 'FREQ=DAILY;COUNT=-2',
      'non-numeric INTERVAL': 'FREQ=DAILY;INTERVAL=two',
      'duplicate key': 'FREQ=DAILY;INTERVAL=1;INTERVAL=2',
      'BYDAY with daily frequency': 'FREQ=DAILY;BYDAY=MO',
      'BYDAY with monthly frequency': 'FREQ=MONTHLY;BYDAY=MO',
      'naive UNTIL': 'FREQ=DAILY;UNTIL=2026-01-31T09:00:00',
      'malformed UNTIL': 'FREQ=DAILY;UNTIL=not-a-date',
      'part without value': 'FREQ=DAILY;INTERVAL=',
      'part without key': 'FREQ=DAILY;=2',
      'empty BYDAY': 'FREQ=WEEKLY;BYDAY=',
    };

    for (final entry in invalidRules.entries) {
      test('rejects ${entry.key}', () {
        expect(
          () => RecurrenceRule.parse(entry.value),
          throwsA(isA<SchedulingValidationException>()),
        );
      });
    }
  });

  group('expandOccurrences', () {
    test('daily returns every day in order, excluding to', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 1, 8, 0, 0),
        time: time,
      );

      expect(localDays(result), [5, 6, 7]);
      expect(localHours(result), [9, 9, 9]);
    });

    test('keeps the seconds and includes the start-day occurrence', () {
      final result = expandOccurrences(
        seriesStart: tz.TZDateTime(newYork, 2026, 1, 5, 9, 30, 45),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 1, 8, 0, 0),
        time: time,
      );

      expect(localDays(result), [5, 6, 7]);
      expect(localSeconds(result), [45, 45, 45]);
    });

    test('a from before the series starts at the series start', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 1, 1, 0, 0),
        to: time.localDate(2026, 1, 7, 0, 0),
        time: time,
      );

      expect(localDays(result), [5, 6]);
    });

    test('returns empty when from is after to', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 1, 8, 0, 0),
        to: time.localDate(2026, 1, 5, 0, 0),
        time: time,
      );

      expect(result, isEmpty);
    });

    test('interval skips alternate days', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY;INTERVAL=2'),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 1, 11, 0, 0),
        time: time,
      );

      expect(localDays(result), [5, 7, 9]);
    });

    test('count runs from the series start, not from from', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY;COUNT=3'),
        from: time.localDate(2026, 1, 6, 0, 0),
        to: time.localDate(2026, 1, 20, 0, 0),
        time: time,
      );

      expect(localDays(result), [6, 7]);
    });

    test('UNTIL exactly at an occurrence includes it', () {
      final cutoff = time.localDate(2026, 1, 7, 9, 0).toUtc();
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse(
          'FREQ=DAILY;UNTIL=${cutoff.toIso8601String()}',
        ),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 1, 10, 0, 0),
        time: time,
      );

      expect(localDays(result), [5, 6, 7]);
    });

    test('UNTIL one millisecond before an occurrence excludes it', () {
      final cutoff = time
          .localDate(2026, 1, 7, 9, 0)
          .toUtc()
          .subtract(const Duration(milliseconds: 1));
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse(
          'FREQ=DAILY;UNTIL=${cutoff.toIso8601String()}',
        ),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 1, 10, 0, 0),
        time: time,
      );

      expect(localDays(result), [5, 6]);
    });

    test('weekly BYDAY is ordered and skips days before the series', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 7, 9, 0),
        rule: RecurrenceRule.parse('FREQ=WEEKLY;BYDAY=MO,WE,FR'),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 1, 17, 0, 0),
        time: time,
      );

      expect(localDays(result), [7, 9, 12, 14, 16]);
      expect(localHours(result), [9, 9, 9, 9, 9]);
    });

    test('monthly on Jan 31 skips months without that day', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 31, 9, 0),
        rule: RecurrenceRule.parse('FREQ=MONTHLY;COUNT=3'),
        from: time.localDate(2026, 1, 1, 0, 0),
        to: time.localDate(2027, 1, 1, 0, 0),
        time: time,
      );

      expect(localDays(result), [31, 31, 31]);
      expect(
        [for (final value in result) tz.TZDateTime.from(value, newYork).month],
        [1, 3, 5],
      );
    });

    test('keeps the wall clock across spring forward', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 3, 6, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 3, 6, 0, 0),
        to: time.localDate(2026, 3, 10, 0, 0),
        time: time,
      );

      expect(localDays(result), [6, 7, 8, 9]);
      expect(localHours(result), [9, 9, 9, 9]);
    });

    test('keeps the wall clock across fall back', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 10, 30, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 10, 30, 0, 0),
        to: time.localDate(2026, 11, 3, 0, 0),
        time: time,
      );

      expect(localDays(result), [30, 31, 1, 2]);
      expect(localHours(result), [9, 9, 9, 9]);
    });

    test('limit caps the result', () {
      final result = expandOccurrences(
        seriesStart: time.localDate(2026, 1, 5, 9, 0),
        rule: RecurrenceRule.parse('FREQ=DAILY'),
        from: time.localDate(2026, 1, 5, 0, 0),
        to: time.localDate(2026, 2, 5, 0, 0),
        limit: 3,
        time: time,
      );

      expect(localDays(result), [5, 6, 7]);
    });

    test('rejects a non-positive limit', () {
      expect(
        () => expandOccurrences(
          seriesStart: time.localDate(2026, 1, 5, 9, 0),
          rule: RecurrenceRule.parse('FREQ=DAILY'),
          from: time.localDate(2026, 1, 5, 0, 0),
          to: time.localDate(2026, 1, 8, 0, 0),
          limit: 0,
          time: time,
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
    });

    test('throws when the range is beyond the safety cap', () {
      expect(
        () => expandOccurrences(
          seriesStart: time.localDate(2026, 1, 31, 9, 0),
          rule: RecurrenceRule.parse('FREQ=MONTHLY'),
          from: time.localDate(3026, 1, 1, 0, 0),
          to: time.localDate(3026, 2, 1, 0, 0),
          time: time,
        ),
        throwsA(isA<SchedulingValidationException>()),
      );
    });
  });
}
