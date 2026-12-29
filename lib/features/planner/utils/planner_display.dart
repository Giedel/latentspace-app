import '../../../core/notifications/reminder_notification_service.dart'
    show ReminderAlert;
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
/// Near days read as "Today", "Tomorrow" or "Yesterday"; other days use the
/// short weekday, day and month, with the year only when it differs from
/// [now]'s year.
String plannerDayLabel(DateTime day, {required DateTime now}) {
  final local = day.toLocal();
  final current = now.toLocal();
  if (_sameDay(local, current)) return 'Today';
  if (_sameDay(local, _addCalendarDays(current, 1))) {
    return 'Tomorrow';
  }
  if (_sameDay(local, _addCalendarDays(current, -1))) {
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
///
/// [use24HourFormat] follows the platform clock preference.
String plannerDateTimeLabel(DateTime value, {bool use24HourFormat = true}) {
  return plannerDateTimeRangeLabel(
    value,
    null,
    use24HourFormat: use24HourFormat,
  );
}

/// Date and time range label such as `Tue 22 Dec · 09:00 – 10:30`.
///
/// It keeps the date visible for rows that are not under a day header, such as
/// overdue or far-future to-dos. [use24HourFormat] follows the platform clock
/// preference.
String plannerDateTimeRangeLabel(
  DateTime at,
  DateTime? endAt, {
  bool use24HourFormat = true,
}) {
  final local = at.toLocal();
  final weekday = _weekdays[local.weekday - 1];
  final month = _months[local.month - 1];
  final range = plannerTimeRangeLabel(
    at,
    endAt,
    use24HourFormat: use24HourFormat,
  );
  return '$weekday ${local.day} $month · $range';
}

/// Clock label such as `09:05`, or `9:05 AM` on a 12-hour clock.
String plannerTimeLabel(DateTime at, {bool use24HourFormat = true}) {
  final local = at.toLocal();
  if (!use24HourFormat) {
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final period = local.hour < 12 ? 'AM' : 'PM';
    return '$hour:${_two(local.minute)} $period';
  }
  return '${_two(local.hour)}:${_two(local.minute)}';
}

/// A time range such as `09:00 – 10:30`, or just the start without an end.
String plannerTimeRangeLabel(
  DateTime at,
  DateTime? endAt, {
  bool use24HourFormat = true,
}) {
  final startLabel = plannerTimeLabel(at, use24HourFormat: use24HourFormat);
  if (endAt == null || !endAt.isAfter(at)) return startLabel;
  final endLabel = plannerTimeLabel(endAt, use24HourFormat: use24HourFormat);
  return '$startLabel – $endLabel';
}

/// The form error for an event's start/end pair, or null when it is valid.
///
/// An empty range (end equal to start) is allowed; only an end before the
/// start is rejected.
String? plannerEventRangeError(DateTime? start, DateTime? end) {
  if (start == null || end == null) return null;
  if (end.isBefore(start)) return 'The end must not be before the start.';
  return null;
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

/// Moves [day] by whole calendar days, so DST changes never skip a date.
DateTime _addCalendarDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

String _two(int number) => number.toString().padLeft(2, '0');

/// What to tell the user when a saved reminder will not alert, or null.
String? plannerAlertNotice(ReminderAlert? alert) => switch (alert) {
  ReminderAlert.blocked =>
    'Reminder saved, but it will not alert you. Allow notifications for '
        'LatentSpace in the device settings.',
  ReminderAlert.unavailable =>
    'Reminder saved, but this device cannot show alerts.',
  _ => null,
};
