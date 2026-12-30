import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';

void main() {
  DateTime day(int year, int month, int day) => DateTime.utc(year, month, day);

  BillSchedule every(BillFrequency frequency, DateTime first) =>
      BillSchedule(first: first, frequency: frequency);

  test('a bill of the 31st uses the last day and returns to the 31st', () {
    final schedule = every(BillFrequency.monthly, day(2026, 1, 31));
    expect(schedule.after(day(2026, 1, 31)), day(2026, 2, 28));
    expect(schedule.after(day(2026, 2, 28)), day(2026, 3, 31));
    expect(schedule.after(day(2028, 1, 31)), day(2028, 2, 29));
    expect(schedule.after(day(2026, 12, 31)), day(2027, 1, 31));
  });

  test('a yearly bill of 29 February', () {
    final schedule = every(BillFrequency.yearly, day(2028, 2, 29));
    expect(schedule.after(day(2028, 2, 29)), day(2029, 2, 28));
    expect(schedule.after(day(2031, 12, 1)), day(2032, 2, 29));
  });

  test('a weekly bill keeps its weekday', () {
    final schedule = every(BillFrequency.weekly, day(2026, 1, 1));
    expect(schedule.after(day(2026, 1, 1)), day(2026, 1, 8));
    expect(schedule.after(day(2026, 1, 9)), day(2026, 1, 15));
    expect(schedule.after(day(2026, 1, 7)), day(2026, 1, 8));
  });

  test('nothing is due before the first date', () {
    for (final frequency in BillFrequency.values) {
      final schedule = every(frequency, day(2026, 6, 10));
      expect(schedule.after(day(2020, 1, 1)), day(2026, 6, 10));
    }
  });

  test('a range includes its start and not its end', () {
    final weekly = every(BillFrequency.weekly, day(2026, 1, 1));
    expect(weekly.between(day(2026, 1, 8), day(2026, 1, 22)), [
      day(2026, 1, 8),
      day(2026, 1, 15),
    ]);
    expect(weekly.between(day(2026, 1, 9), day(2026, 1, 15)), isEmpty);
  });

  test('stored names are known, others are not', () {
    expect(BillFrequency.tryParse('monthly'), BillFrequency.monthly);
    expect(BillFrequency.tryParse('daily'), isNull);
  });
}
