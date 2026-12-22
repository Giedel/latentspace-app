import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/recurrence.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';

void main() {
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
}
