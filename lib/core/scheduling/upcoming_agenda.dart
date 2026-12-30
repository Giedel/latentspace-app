import '../database/app_database.dart';
import '../database/daos/reminder_dao.dart';
import '../database/daos/schedule_event_dao.dart';
import '../database/daos/todo_item_dao.dart';
import 'event_details.dart';
import 'recurrence.dart';
import 'scheduling_errors.dart';
import 'scheduling_time.dart';

/// The source of one [UpcomingItem].
enum UpcomingKind {
  /// A schedule event occurrence.
  event,

  /// A reminder.
  reminder,

  /// A dated to-do item.
  todo,
}

/// One entry of the upcoming agenda.
///
/// [key] is stable for the same source occurrence, so a UI can diff two
/// agendas. [at] is a UTC instant; convert it for display.
class UpcomingItem {
  const UpcomingItem({
    required this.key,
    required this.kind,
    required this.sourceId,
    required this.title,
    this.subtitle,
    required this.at,
    this.endAt,
    this.firstDay,
    this.lastDay,
    this.color,
    this.location,
    this.isRecurring = false,
  });

  /// Stable identity, for example `event:<id>:<occurrenceIso>`.
  final String key;

  /// What produced this item.
  final UpcomingKind kind;

  /// The id of the event, reminder or todo behind this item.
  final String sourceId;

  /// The display title.
  final String title;

  /// The parent title for a linked reminder, otherwise null.
  final String? subtitle;

  /// The instant this item is scheduled for, in UTC.
  final DateTime at;

  /// The occurrence end for an event (start plus the event duration), in UTC;
  /// null for reminders and todos.
  final DateTime? endAt;

  /// Whether an event covers whole days. Then [at] is the start of its first
  /// local day and [endAt] the start of the local day after its last one.
  bool get allDay => firstDay != null;

  /// The first and last date of an all-day occurrence, as UTC midnights.
  final DateTime? firstDay;
  final DateTime? lastDay;

  /// The chosen colour of an event, or null for the default.
  final EventColor? color;

  /// Where an event takes place.
  final String? location;

  /// Whether an event is part of a series.
  final bool isRecurring;
}

/// Builds the bounded upcoming agenda from the scheduling DAOs.
///
/// The range is half-open `[from, to)` and never longer than
/// [maxDays] days; each recurring series adds at most [maxOccurrencesPerSeries]
/// occurrences. That keeps a normal call far away from the recurrence
/// expansion safety cap.
class UpcomingAgenda {
  UpcomingAgenda({
    required ScheduleEventDao events,
    required ReminderDao reminders,
    required TodoItemDao todos,
    required SchedulingTime time,
    required DateTime Function() clock,
  }) : _events = events, // ignore: prefer_initializing_formals
       _reminders = reminders, // ignore: prefer_initializing_formals
       _todos = todos, // ignore: prefer_initializing_formals
       _time = time, // ignore: prefer_initializing_formals
       _clock = clock; // ignore: prefer_initializing_formals

  /// The largest accepted agenda limit.
  static const int maxLimit = 200;

  /// The longest agenda horizon, in days.
  static const int maxDays = 90;

  /// The most occurrences one recurring series may add.
  static const int maxOccurrencesPerSeries = 100;

  final ScheduleEventDao _events;
  final ReminderDao _reminders;
  final TodoItemDao _todos;
  final SchedulingTime _time;
  final DateTime Function() _clock;

  /// Returns the agenda in `[from, to)`, ordered by instant, kind and id.
  ///
  /// [from] defaults to the current instant and [to] to [from] plus [maxDays]
  /// days; a later [to] is clamped. Throws [SchedulingValidationException] for
  /// a limit outside `1..maxLimit`.
  Future<List<UpcomingItem>> build({
    DateTime? from,
    DateTime? to,
    int limit = 100,
  }) async {
    if (limit <= 0 || limit > maxLimit) {
      throw const SchedulingValidationException(
        'Limit must be between 1 and $maxLimit',
      );
    }
    final items = await buildRange(from ?? _clock(), to);
    return items.length > limit ? items.sublist(0, limit) : items;
  }

  /// Everything in `[from, to)`, for a calendar that must not leave out the end
  /// of a full month. The range is at most [maxDays] days.
  Future<List<UpcomingItem>> buildRange(DateTime from, [DateTime? to]) async {
    final start = from.toUtc();
    final horizonEnd = start.add(const Duration(days: maxDays));
    final requestedEnd = to?.toUtc() ?? horizonEnd;
    final end = requestedEnd.isAfter(horizonEnd) ? horizonEnd : requestedEnd;
    if (!end.isAfter(start)) return const [];

    final items = <UpcomingItem>[];
    await _addEvents(items, start, end);
    await _addReminders(items, start, end);
    await _addTodos(items, start, end);
    items.sort(_compare);
    return items;
  }

  Future<void> _addEvents(
    List<UpcomingItem> items,
    DateTime from,
    DateTime to,
  ) async {
    // All-day events are stored as dates. Their local days can be up to a day
    // away from those, so a wider range is read and then checked exactly.
    const margin = Duration(days: 1);
    for (final event in await _events.getAgendaEvents(
      from.subtract(margin),
      to.add(margin),
    )) {
      if (event.recurrenceRule != null) continue;
      final (start, end) = _localRange(event);
      if (start.isBefore(to) && (!start.isBefore(from) || end.isAfter(from))) {
        _addEventOccurrence(items, event, start, end);
      }
    }
    for (final event in await _events.getRecurringEvents()) {
      final (start, end) = _localRange(event);
      if (!start.isBefore(to)) continue;
      final duration = end.difference(start);
      final occurrences = expandOccurrences(
        seriesStart: start,
        rule: RecurrenceRule.parse(event.recurrenceRule!),
        // Start one event length early so an occurrence that is still in
        // progress at [from] is expanded as well. A local day can be an hour
        // longer than the first one.
        from: from.subtract(event.allDay ? duration + margin : duration),
        to: to,
        limit: maxOccurrencesPerSeries,
        time: _time,
      );
      for (final occurrence in occurrences) {
        final occurrenceEnd = event.allDay
            ? _time.addLocalDays(
                occurrence,
                event.endAt.difference(event.startAt).inDays,
              )
            : occurrence.add(duration);
        // Keep occurrences that start in range or are still running at
        // [from]; finished ones must not reappear.
        if (occurrence.isBefore(from) && !occurrenceEnd.isAfter(from)) {
          continue;
        }
        _addEventOccurrence(items, event, occurrence, occurrenceEnd);
      }
    }
  }

  /// [instant] without its time zone. A `TZDateTime` keeps its type in `toUtc`,
  /// and its `toLocal` then ignores the zone of the device.
  static DateTime _plainUtc(DateTime instant) =>
      DateTime.fromMicrosecondsSinceEpoch(
        instant.microsecondsSinceEpoch,
        isUtc: true,
      );

  /// The instants an event covers here; whole days start at local midnight.
  (DateTime, DateTime) _localRange(ScheduleEvent event) {
    if (!event.allDay) return (event.startAt, event.endAt);
    DateTime midnight(DateTime date) =>
        _time.localDate(date.year, date.month, date.day, 0, 0);
    return (midnight(event.startAt), midnight(event.endAt));
  }

  void _addEventOccurrence(
    List<UpcomingItem> items,
    ScheduleEvent event,
    DateTime start,
    DateTime end,
  ) {
    final at = _plainUtc(start);
    final firstDay = event.allDay
        ? DateTime.utc(start.year, start.month, start.day)
        : null;
    items.add(
      UpcomingItem(
        key: 'event:${event.id}:${at.toIso8601String()}',
        kind: UpcomingKind.event,
        sourceId: event.id,
        title: event.title,
        at: at,
        endAt: _plainUtc(end),
        firstDay: firstDay,
        lastDay: firstDay?.add(event.lastDay.difference(event.firstDay)),
        color: EventColor.tryParse(event.color),
        location: event.location,
        isRecurring: event.recurrenceRule != null,
      ),
    );
  }

  Future<void> _addReminders(
    List<UpcomingItem> items,
    DateTime from,
    DateTime to,
  ) async {
    for (final reminder in await _reminders.getUpcomingReminders(from)) {
      if (!reminder.triggerAt.isBefore(to)) continue;
      if (await _reminderItem(reminder) case final item?) items.add(item);
    }
  }

  /// Reminders that were due at or before [now] and never alerted, oldest
  /// first and at most [maxLimit].
  Future<List<UpcomingItem>> missedReminders(DateTime now) async => [
    for (final reminder in await _reminders.getDueReminders(
      now,
      limit: maxLimit,
    ))
      ?await _reminderItem(reminder),
  ];

  /// The agenda entry of [reminder], or null when its parent is deleted.
  Future<UpcomingItem?> _reminderItem(Reminder reminder) async {
    final subtitle = await _parentTitle(reminder);
    final isLinked = reminder.eventId != null || reminder.todoId != null;
    if (isLinked && subtitle == null) return null;
    return UpcomingItem(
      key: 'reminder:${reminder.id}',
      kind: UpcomingKind.reminder,
      sourceId: reminder.id,
      title: reminder.title ?? subtitle ?? 'Reminder',
      subtitle: subtitle,
      at: reminder.triggerAt,
    );
  }

  /// The active parent's title, or null when the parent is missing/deleted.
  Future<String?> _parentTitle(Reminder reminder) async {
    final eventId = reminder.eventId;
    if (eventId != null) {
      final event = await _events.findById(eventId);
      return event == null || event.deletedAt != null ? null : event.title;
    }
    final todoId = reminder.todoId;
    if (todoId != null) {
      final todo = await _todos.findById(todoId);
      return todo == null || todo.deletedAt != null ? null : todo.title;
    }
    return null;
  }

  Future<void> _addTodos(
    List<UpcomingItem> items,
    DateTime from,
    DateTime to,
  ) async {
    for (final todo in await _todos.getUpcomingTodos(from)) {
      final dueAt = todo.dueAt;
      if (dueAt == null || !dueAt.isBefore(to)) continue;
      items.add(
        UpcomingItem(
          key: 'todo:${todo.id}',
          kind: UpcomingKind.todo,
          sourceId: todo.id,
          title: todo.title,
          at: dueAt,
        ),
      );
    }
  }

  static int _compare(UpcomingItem a, UpcomingItem b) {
    final byInstant = a.at.compareTo(b.at);
    if (byInstant != 0) return byInstant;
    final byKind = a.kind.index.compareTo(b.kind.index);
    if (byKind != 0) return byKind;
    final bySource = a.sourceId.compareTo(b.sourceId);
    if (bySource != 0) return bySource;
    return a.key.compareTo(b.key);
  }
}
