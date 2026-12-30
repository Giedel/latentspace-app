import 'dart:math' as math;

import '../../../core/scheduling/upcoming_agenda.dart';

/// The local date of [value], as a local midnight.
DateTime calendarDay(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// Moves [day] by whole days. Days with a clock change keep their date.
DateTime addCalendarDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// The days from [a] to [b].
int calendarDaysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// The first day of the week with [day]. [firstWeekday] counts from Sunday, 0.
DateTime startOfWeek(DateTime day, int firstWeekday) =>
    addCalendarDays(day, -((day.weekday - firstWeekday) % 7));

/// The weeks that show the month of [day], each by its first day.
List<DateTime> weeksOfMonth(DateTime day, int firstWeekday) {
  final last = DateTime(day.year, day.month + 1, 0);
  final weeks = <DateTime>[];
  var week = startOfWeek(DateTime(day.year, day.month), firstWeekday);
  while (!week.isAfter(last)) {
    weeks.add(week);
    week = addCalendarDays(week, 7);
  }
  return weeks;
}

/// The local days an item covers.
extension CalendarItemDays on UpcomingItem {
  DateTime get startDay => switch (firstDay) {
    final day? => DateTime(day.year, day.month, day.day),
    null => calendarDay(at),
  };

  DateTime get endDay {
    if (lastDay case final day?) return DateTime(day.year, day.month, day.day);
    final end = endAt;
    if (end == null || !end.isAfter(at)) return startDay;
    // An event until midnight does not reach into the next day.
    return calendarDay(end.subtract(const Duration(milliseconds: 1)));
  }

  bool covers(DateTime day) => !day.isBefore(startDay) && !day.isAfter(endDay);

  /// Whether it belongs above the hours: whole days, or a day and longer.
  bool get isLong =>
      allDay || (endAt != null && endAt!.difference(at).inHours >= 24);
}

/// Where a timed event sits in the hours of one day.
class TimelineBlock {
  const TimelineBlock({
    required this.item,
    required this.startMinute,
    required this.endMinute,
    required this.column,
    required this.columns,
  });

  final UpcomingItem item;

  /// Minutes since midnight, cut off at the ends of the day.
  final int startMinute;
  final int endMinute;

  /// Overlapping events share the width: this is place [column] of [columns].
  final int column;
  final int columns;
}

/// Free time between two events of one day.
class TimelineGap {
  const TimelineGap(this.startMinute, this.endMinute);

  final int startMinute;
  final int endMinute;

  /// Such as "2h free" or "1.5h free".
  String get label {
    final halves = (endMinute - startMinute) ~/ 30;
    return '${halves.isEven ? '${halves ~/ 2}' : '${halves / 2}'}h free';
  }
}

const _minutesPerDay = 24 * 60;

/// Places the timed events of [day] and puts overlapping ones side by side.
///
/// An event takes up at least [minMinutes], so short ones that are drawn
/// taller than they last never cover each other.
List<TimelineBlock> layoutTimeline(
  Iterable<UpcomingItem> items,
  DateTime day, {
  required int minMinutes,
}) {
  final placed =
      [
        for (final item in items)
          if (item.kind == UpcomingKind.event &&
              !item.isLong &&
              item.covers(day))
            _minutesOn(item, day),
      ]..sort((a, b) {
        final byStart = a.start.compareTo(b.start);
        return byStart != 0 ? byStart : b.end.compareTo(a.end);
      });

  final blocks = <TimelineBlock>[];
  var group = <({UpcomingItem item, int start, int end, int column})>[];
  var groupEnd = -1;
  void endGroup() {
    if (group.isEmpty) return;
    final columns = group.map((entry) => entry.column).reduce(math.max) + 1;
    blocks.addAll([
      for (final entry in group)
        TimelineBlock(
          item: entry.item,
          startMinute: entry.start,
          endMinute: entry.end,
          column: entry.column,
          columns: columns,
        ),
    ]);
    group = [];
  }

  for (final (:item, :start, :end) in placed) {
    int shownEnd(int start, int end) => math.max(end, start + minMinutes);
    if (start >= groupEnd) {
      endGroup();
      groupEnd = -1;
    }
    final taken = {
      for (final entry in group)
        if (shownEnd(entry.start, entry.end) > start) entry.column,
    };
    var column = 0;
    while (taken.contains(column)) {
      column++;
    }
    group.add((item: item, start: start, end: end, column: column));
    groupEnd = math.max(groupEnd, shownEnd(start, end));
  }
  endGroup();
  return blocks;
}

({UpcomingItem item, int start, int end}) _minutesOn(
  UpcomingItem item,
  DateTime day,
) {
  final start = item.at.toLocal();
  final end = (item.endAt ?? item.at).toLocal();
  return (
    item: item,
    start: item.startDay.isBefore(day) ? 0 : start.hour * 60 + start.minute,
    end: calendarDay(end).isAfter(day)
        ? _minutesPerDay
        : end.hour * 60 + end.minute,
  );
}

/// The free time of [minMinutes] or more between the first and last event.
List<TimelineGap> timelineGaps(
  List<TimelineBlock> blocks, {
  int minMinutes = 90,
}) {
  final gaps = <TimelineGap>[];
  int? end;
  for (final block in blocks) {
    if (end != null && block.startMinute - end >= minMinutes) {
      gaps.add(TimelineGap(end, block.startMinute));
    }
    end = math.max(end ?? 0, block.endMinute);
  }
  return gaps;
}

/// A bar over one or more days in a week of the month view.
class MonthBar {
  const MonthBar({
    required this.item,
    required this.row,
    required this.column,
    required this.days,
    required this.startsBefore,
    required this.endsAfter,
  });

  final UpcomingItem item;
  final int row;

  /// The first day it covers in this week, from 0 to 6.
  final int column;
  final int days;

  /// Whether it goes on in the week before or after.
  final bool startsBefore;
  final bool endsAfter;
}

/// The bars of one week, at most [maxRows] of them on a day, and how many
/// items each day has no room for.
({List<MonthBar> bars, List<int> hidden}) layoutMonthWeek(
  Iterable<UpcomingItem> items,
  DateTime week, {
  required int maxRows,
}) {
  final lastDay = addCalendarDays(week, 6);
  final shown =
      items
          .where(
            (item) =>
                !item.startDay.isAfter(lastDay) && !item.endDay.isBefore(week),
          )
          .toList()
        ..sort((a, b) {
          // Long bars first, so a bar stays in one row for its whole week.
          final byLength = calendarDaysBetween(
            b.startDay,
            b.endDay,
          ).compareTo(calendarDaysBetween(a.startDay, a.endDay));
          return byLength != 0 ? byLength : a.at.compareTo(b.at);
        });

  final bars = <MonthBar>[];
  final hidden = List.filled(7, 0);
  final taken = [for (var day = 0; day < 7; day++) <int>{}];
  for (final item in shown) {
    final first = math.max(0, calendarDaysBetween(week, item.startDay));
    final last = math.min(6, calendarDaysBetween(week, item.endDay));
    var row = 0;
    while ([for (var day = first; day <= last; day++) taken[day]]
        .any((rows) => rows.contains(row))) {
      row++;
    }
    if (row >= maxRows) {
      for (var day = first; day <= last; day++) {
        hidden[day]++;
      }
      continue;
    }
    for (var day = first; day <= last; day++) {
      taken[day].add(row);
    }
    bars.add(
      MonthBar(
        item: item,
        row: row,
        column: first,
        days: last - first + 1,
        startsBefore: item.startDay.isBefore(week),
        endsAfter: item.endDay.isAfter(lastDay),
      ),
    );
  }
  return (bars: bars, hidden: hidden);
}
