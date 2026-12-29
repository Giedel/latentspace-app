import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/gateway/time_words.dart';

void main() {
  test('works out the one day someone named', () {
    final now = DateTime(2026, 12, 29, 15); // A Tuesday.
    String? day(String text) =>
        TimeWords.dayIn(text, now)?.toIso8601String().substring(0, 10);
    expect(day('Haircut on Friday at 3 pm'), '2027-01-01');
    expect(day('Call mom Tomorrow at 5'), '2026-12-30');
    expect(day('Gym on Monday'), '2027-01-04');
    expect(day('Dinner tonight at 7'), '2026-12-29');
    for (final unclear in [
      'Gym on Tuesday',
      'Lunch next Friday',
      'Remind me the day before Friday',
      'Remind me today about Friday',
      'Dentist on Friday, January 8',
      'Gym at 7',
      "Remind me at 8 about tomorrow's exam",
    ]) {
      expect(day(unclear), isNull, reason: unclear);
    }
  });

  test('recognises a time of day, but not a date', () {
    for (final text in [
      'Remind me at 5 pm',
      'Haircut on January 3 at 15:00',
      'Call mom tomorrow morning',
      'Yoga at seven',
      'Remind me in an hour',
      'Bukas ng 5 ng hapon',
      'Company outing on Friday, all day',
    ]) {
      expect(TimeWords.isIn(text), isTrue, reason: text);
    }
    for (final text in [
      'Add an event called Yoga for tomorrow',
      'Dentist on January 3',
      'Dentist on 3 January 2027',
      'Party on the 14th',
      'Trip on 2027-01-03',
      'Meeting on 1/14',
    ]) {
      expect(TimeWords.isIn(text), isFalse, reason: text);
    }
  });
}
