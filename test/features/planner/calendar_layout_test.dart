import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:latentspace/features/planner/utils/calendar_layout.dart';

void main() {
  final day = DateTime(2026, 12, 22);

  UpcomingItem event(String id, DateTime start, DateTime end) => UpcomingItem(
    key: id,
    kind: UpcomingKind.event,
    sourceId: id,
    title: id,
    at: start.toUtc(),
    endAt: end.toUtc(),
  );

  UpcomingItem at(String id, double from, double to) => event(
    id,
    day.add(Duration(minutes: (from * 60).round())),
    day.add(Duration(minutes: (to * 60).round())),
  );

  UpcomingItem days(String id, int first, int last) => UpcomingItem(
    key: id,
    kind: UpcomingKind.event,
    sourceId: id,
    title: id,
    at: DateTime(2026, 12, first).toUtc(),
    endAt: DateTime(2026, 12, last + 1).toUtc(),
    firstDay: DateTime.utc(2026, 12, first),
    lastDay: DateTime.utc(2026, 12, last),
  );

  String describe(List<TimelineBlock> blocks) => [
    for (final block in blocks)
      '${block.item.key}:${block.startMinute}-${block.endMinute}'
          '@${block.column}/${block.columns}',
  ].join(' ');

  String place(List<UpcomingItem> items, [DateTime? on]) =>
      describe(layoutTimeline(items, on ?? day, minMinutes: 30));

  group('weeks', () {
    test('start on the given weekday', () {
      expect(startOfWeek(day, 0), DateTime(2026, 12, 20));
      expect(startOfWeek(day, 1), DateTime(2026, 12, 21));
      expect(startOfWeek(DateTime(2026, 12, 20), 0), DateTime(2026, 12, 20));
      expect(startOfWeek(DateTime(2026, 12, 20), 1), DateTime(2026, 12, 14));
    });

    test('cover the whole month', () {
      final weeks = weeksOfMonth(day, 1);
      expect(weeks.first, DateTime(2026, 11, 30));
      expect(weeks.last, DateTime(2026, 12, 28));
      expect(weeksOfMonth(DateTime(2027, 2, 10), 1), hasLength(4));
    });
  });

  group('timeline', () {
    test('events one after the other use the full width', () {
      expect(
        place([at('b', 10, 11), at('a', 9, 10)]),
        'a:540-600@0/1 b:600-660@0/1',
      );
    });

    test('overlapping events share it, and a free column is used again', () {
      expect(
        place([
          at('a', 9, 12),
          at('b', 9, 10),
          at('c', 10, 11),
          at('d', 13, 14),
        ]),
        'a:540-720@0/2 b:540-600@1/2 c:600-660@1/2 d:780-840@0/1',
      );
    });

    test('short events do not cover the next one', () {
      expect(
        place([at('a', 9, 9.1), at('b', 9.25, 10)]),
        'a:540-546@0/2 b:555-600@1/2',
      );
    });

    test('an event over midnight is cut at both days', () {
      final night = at('n', 22, 26);
      expect(place([night]), 'n:1320-1440@0/1');
      expect(place([night], addCalendarDays(day, 1)), 'n:0-120@0/1');
      expect(place([at('m', 22, 24)], addCalendarDays(day, 1)), '');
    });

    test('whole days and longer are not among the hours', () {
      expect(place([days('a', 22, 22), at('b', 9, 40)]), '');
      expect(at('b', 9, 40).isLong, isTrue);
    });

    test('gaps count from the last end', () {
      final blocks = layoutTimeline(
        [at('a', 9, 12), at('b', 9, 10), at('c', 13.5, 14), at('d', 15, 16)],
        day,
        minMinutes: 30,
      );
      final gaps = timelineGaps(blocks);
      expect(gaps.map((gap) => gap.label), ['1.5h free']);
      expect(gaps.single.startMinute, 720);
      expect(const TimelineGap(0, 120).label, '2h free');
    });
  });

  group('month', () {
    final week = DateTime(2026, 12, 21);

    test('long bars come first and keep their row', () {
      final (:bars, :hidden) = layoutMonthWeek(
        [at('a', 9, 10), days('trip', 19, 23), days('late', 26, 30)],
        week,
        maxRows: 3,
      );
      expect(
        [
          for (final bar in bars)
            '${bar.item.key} row ${bar.row} from ${bar.column} for '
                '${bar.days} ${bar.startsBefore} ${bar.endsAfter}',
        ],
        [
          'trip row 0 from 0 for 3 true false',
          'late row 0 from 5 for 2 false true',
          'a row 1 from 1 for 1 false false',
        ],
      );
      expect(hidden, List.filled(7, 0));
    });

    test('counts what has no room', () {
      final (:bars, :hidden) = layoutMonthWeek(
        [for (var i = 0; i < 5; i++) at('e$i', 9, 10)],
        week,
        maxRows: 2,
      );
      expect(bars, hasLength(2));
      expect(hidden, [0, 3, 0, 0, 0, 0, 0]);
    });
  });
}
