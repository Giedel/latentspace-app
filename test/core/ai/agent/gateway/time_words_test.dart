import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/gateway/time_words.dart';

void main() {
  test('the one time a request names is recognised', () {
    for (final (text, isMove, time) in [
      ('Move my dentist appointment to 4 pm', true, (16, 0, true)),
      ('Move my 2 pm meeting to 4:30pm', true, (16, 30, true)),
      ('Move room 5 to 16:15', true, (16, 15, true)),
      ('Move it to noon', true, (12, 0, true)),
      ('Move lunch to 12 am', true, (0, 0, true)),
      ('Move it to Friday at 7', true, (7, 0, false)),
      ('Add yoga tomorrow at 7 am', false, (7, 0, true)),
      ('Remind me to call mom at 8:30 p.m.', false, (20, 30, true)),
      ('Lunch on December 30 at 1 pm', false, (13, 0, true)),
    ]) {
      final found = TimeWords.timeIn(text, isMove: isMove);
      expect(
        found == null ? null : (found.hour, found.minute, found.isExact),
        time,
        reason: text,
      );
    }
  });

  test('a time that may not be the start is left alone', () {
    for (final (text, isMove) in [
      ('Change the end of my meeting to end at 5 pm', true),
      ('Extend my meeting until 5 pm', true),
      ('Move my meeting two hours later', true),
      ('Move my meeting to Friday', true),
      ('Meeting from 3 to 4 pm', false),
      ('Meeting 3 to 4 pm', false),
      ('Meeting at 3 pm and lunch at 1 pm', false),
      ('Remind me in 2 hours', false),
      ('Move lunch to 1 pm and dinner to 7 pm', true),
      ('Remind me an hour ahead of my 3 pm meeting', false),
      ('Add lunch at 1 pm and remind me an hour earlier', false),
    ]) {
      expect(TimeWords.timeIn(text, isMove: isMove), isNull, reason: text);
    }
  });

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
