import '../database/app_database.dart' show ScheduleEvent;

/// The colours an event can have. The names are stored, so they must not
/// change; the UI decides how each one looks.
enum EventColor {
  lavender,
  teal,
  amber,
  rose,
  blue,
  slate;

  /// The colour named [name], or null when there is none.
  static EventColor? tryParse(String? name) => values.asNameMap()[name];
}

/// The calendar dates of an all-day event, as UTC midnights.
///
/// Only meaningful when [ScheduleEvent.allDay] is true.
extension AllDayDates on ScheduleEvent {
  DateTime get firstDay => startAt;

  /// The last day the event covers. The stored end is the day after it.
  DateTime get lastDay => endAt.subtract(const Duration(days: 1));
}
