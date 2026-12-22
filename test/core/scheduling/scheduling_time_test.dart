import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/scheduling_time.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  late tz.Location newYork;
  late tz.Location manila;

  setUpAll(() {
    tzdata.initializeTimeZones();
    newYork = tz.getLocation('America/New_York');
    manila = tz.getLocation('Asia/Manila');
  });

  void expectLocalFields(
    DateTime value,
    tz.Location zone, {
    required int year,
    required int month,
    required int day,
    required int hour,
    required int minute,
  }) {
    final local = tz.TZDateTime.from(value, zone);
    expect(local.year, year);
    expect(local.month, month);
    expect(local.day, day);
    expect(local.hour, hour);
    expect(local.minute, minute);
  }

  group('SchedulingTime', () {
    test('defaults to the machine zone when no zone is given', () {
      expect(SchedulingTime().zone, tz.local);
    });

    test('resolves the machine zone lazily after a zone change', () {
      final time = SchedulingTime();
      final original = tz.local;
      addTearDown(() => tz.setLocalLocation(original));

      tz.setLocalLocation(manila);

      expect(time.zone, manila);
      expect(
        tz.TZDateTime.from(time.localDate(2026, 5, 20, 8, 15), manila).hour,
        8,
      );
    });

    test('keeps an explicitly injected zone after a zone change', () {
      final time = SchedulingTime(zone: newYork);
      final original = tz.local;
      addTearDown(() => tz.setLocalLocation(original));

      tz.setLocalLocation(manila);

      expect(time.zone, newYork);
    });

    test('localDate returns an instant with the requested local fields', () {
      final time = SchedulingTime(zone: newYork);

      final value = time.localDate(2026, 7, 4, 14, 30);

      expectLocalFields(
        value,
        newYork,
        year: 2026,
        month: 7,
        day: 4,
        hour: 14,
        minute: 30,
      );
    });

    test('toUtc and toLocal round-trip an instant', () {
      final time = SchedulingTime(zone: manila);
      final local = time.localDate(2026, 5, 20, 8, 15);

      final utc = time.toUtc(local);

      expect(utc.isUtc, isTrue);
      expect(utc, local.toUtc());
      expectLocalFields(
        time.toLocal(utc),
        manila,
        year: 2026,
        month: 5,
        day: 20,
        hour: 8,
        minute: 15,
      );
    });

    test('startOfLocalDay keeps the calendar day and sets midnight', () {
      final time = SchedulingTime(zone: newYork);
      final instant = time.localDate(2026, 3, 8, 9, 0).toUtc();

      final start = time.startOfLocalDay(instant);

      expectLocalFields(
        start,
        newYork,
        year: 2026,
        month: 3,
        day: 8,
        hour: 0,
        minute: 0,
      );
    });

    test('addLocalDays preserves wall clock across spring forward', () {
      final time = SchedulingTime(zone: newYork);
      final before = time.localDate(2026, 3, 7, 9, 0);

      final after = time.addLocalDays(before, 1);

      expectLocalFields(
        after,
        newYork,
        year: 2026,
        month: 3,
        day: 8,
        hour: 9,
        minute: 0,
      );
      expect(after.difference(before).inHours, 23);
    });

    test('addLocalDays preserves wall clock across fall back', () {
      final time = SchedulingTime(zone: newYork);
      final before = time.localDate(2026, 10, 31, 9, 0);

      final after = time.addLocalDays(before, 1);

      expectLocalFields(
        after,
        newYork,
        year: 2026,
        month: 11,
        day: 1,
        hour: 9,
        minute: 0,
      );
      expect(after.difference(before).inHours, 25);
    });

    test('localDate keeps seconds and milliseconds', () {
      final time = SchedulingTime(zone: newYork);

      final local = tz.TZDateTime.from(
        time.localDate(2026, 7, 4, 14, 30, 45, 123),
        newYork,
      );

      expect(local.second, 45);
      expect(local.millisecond, 123);
    });

    test('addLocalDays preserves seconds and milliseconds', () {
      final time = SchedulingTime(zone: newYork);
      final before = tz.TZDateTime(newYork, 2026, 3, 7, 9, 30, 45, 123);

      final local = tz.TZDateTime.from(time.addLocalDays(before, 1), newYork);

      expect(
        [local.hour, local.minute, local.second, local.millisecond],
        [9, 30, 45, 123],
      );
    });

    test('addLocalMonths preserves seconds and milliseconds', () {
      final time = SchedulingTime(zone: newYork);
      final before = tz.TZDateTime(newYork, 2026, 1, 15, 9, 30, 45, 123);

      final local = tz.TZDateTime.from(
        time.addLocalMonths(before, 1)!,
        newYork,
      );

      expect(
        [local.hour, local.minute, local.second, local.millisecond],
        [9, 30, 45, 123],
      );
    });

    test('addLocalMonths returns null when the day does not exist', () {
      final time = SchedulingTime(zone: newYork);

      expect(time.addLocalMonths(time.localDate(2026, 1, 31, 9, 0), 1), isNull);
    });

    test('addLocalMonths keeps an existing day and time', () {
      final time = SchedulingTime(zone: newYork);

      final result = time.addLocalMonths(time.localDate(2026, 1, 15, 9, 0), 1);

      expect(result, isNotNull);
      expectLocalFields(
        result!,
        newYork,
        year: 2026,
        month: 2,
        day: 15,
        hour: 9,
        minute: 0,
      );
    });

    test('addLocalMonths handles a leap day by target year', () {
      final time = SchedulingTime(zone: manila);
      final leapDay = time.localDate(2024, 2, 29, 9, 0);

      expect(time.addLocalMonths(leapDay, 12), isNull);

      final fourYears = time.addLocalMonths(leapDay, 48);
      expect(fourYears, isNotNull);
      expectLocalFields(
        fourYears!,
        manila,
        year: 2028,
        month: 2,
        day: 29,
        hour: 9,
        minute: 0,
      );
    });

    test('addLocalMonths crosses a year boundary', () {
      final time = SchedulingTime(zone: manila);

      final result = time.addLocalMonths(time.localDate(2026, 1, 15, 9, 0), -1);

      expect(result, isNotNull);
      expectLocalFields(
        result!,
        manila,
        year: 2025,
        month: 12,
        day: 15,
        hour: 9,
        minute: 0,
      );
    });
  });
}
