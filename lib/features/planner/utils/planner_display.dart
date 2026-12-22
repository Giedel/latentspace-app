import '../../../core/scheduling/upcoming_agenda.dart';

/// The visible filter of the Planner list.
enum PlannerFilter {
  all('All'),
  events('Events'),
  reminders('Reminders'),
  todos('To-dos');

  const PlannerFilter(this.label);

  /// The user-facing label.
  final String label;

  /// Whether a [kind] entry is shown with this filter.
  bool matches(UpcomingKind kind) {
    return switch (this) {
      PlannerFilter.all => true,
      PlannerFilter.events => kind == UpcomingKind.event,
      PlannerFilter.reminders => kind == UpcomingKind.reminder,
      PlannerFilter.todos => kind == UpcomingKind.todo,
    };
  }
}

const List<String> _weekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Human label for the local day that contains [day].
///
/// Near days read as "Today" or "Tomorrow"; other days use the short weekday,
/// day and month, with the year only when it differs from [now]'s year.
String plannerDayLabel(DateTime day, {required DateTime now}) {
  final local = day.toLocal();
  final current = now.toLocal();
  if (_sameDay(local, current)) return 'Today';
  if (_sameDay(local, current.add(const Duration(days: 1)))) {
    return 'Tomorrow';
  }
  if (_sameDay(local, current.subtract(const Duration(days: 1)))) {
    return 'Yesterday';
  }
  final weekday = _weekdays[local.weekday - 1];
  final month = _months[local.month - 1];
  if (local.year == current.year) {
    return '$weekday ${local.day} $month';
  }
  return '$weekday ${local.day} $month ${local.year}';
}

/// Date and time label such as `Tue 22 Dec · 09:05`.
String plannerDateTimeLabel(DateTime value) {
  final local = value.toLocal();
  final weekday = _weekdays[local.weekday - 1];
  final month = _months[local.month - 1];
  return '$weekday ${local.day} $month · ${plannerTimeLabel(local)}';
}

/// 24-hour clock label such as `09:05`.
String plannerTimeLabel(DateTime at) {
  final local = at.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}

/// A time range such as `09:00 – 10:30`, or just the start without an end.
String plannerTimeRangeLabel(DateTime at, DateTime? endAt) {
  if (endAt == null || !endAt.isAfter(at)) return plannerTimeLabel(at);
  return '${plannerTimeLabel(at)} – ${plannerTimeLabel(endAt)}';
}

/// A short, human label for the kind of an entry.
String plannerKindLabel(UpcomingKind kind) {
  return switch (kind) {
    UpcomingKind.event => 'Event',
    UpcomingKind.reminder => 'Reminder',
    UpcomingKind.todo => 'To-do',
  };
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _two(int number) => number.toString().padLeft(2, '0');
