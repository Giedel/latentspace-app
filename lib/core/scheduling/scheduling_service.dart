import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/reminder_dao.dart';
import '../database/daos/schedule_event_dao.dart';
import '../database/daos/todo_item_dao.dart';
import '../database/daos/todo_list_dao.dart';
import '../matching/word_matcher.dart';
import 'event_details.dart';
import 'recurrence.dart';
import 'scheduling_errors.dart';
import 'scheduling_time.dart';
import 'upcoming_agenda.dart';

part 'scheduling_service_core.dart';
part 'scheduling_service_events.dart';
part 'scheduling_service_reminders.dart';
part 'scheduling_service_lists.dart';
part 'scheduling_service_todos.dart';

/// Owns the scheduling business rules above the scheduling DAOs.
///
/// The service validates input, stores every instant in UTC, bounds recurrence
/// expansion, and keeps the parent/reminder lifecycle consistent. Persistence
/// stays in [ScheduleEventDao], [ReminderDao] and [TodoItemDao]; callers never
/// touch the database directly.
///
/// The operations are grouped by domain into [_EventOperations],
/// [_ReminderOperations], [_ListOperations] and [_TodoOperations], sharing the validation helpers
/// of [_SchedulingCore].
///
/// Every write shares one transaction with reading it back, so an error inside
/// an operation means that nothing was saved. A create operation takes an
/// optional id, so a caller that got an error can look up whether it was saved.
///
/// Invalid input and missing or soft-deleted targets fail with
/// [SchedulingValidationException] carrying a safe message, never a raw
/// database error. Reads return null or an empty list instead.
class SchedulingService
    with
        _SchedulingCore,
        _EventOperations,
        _ReminderOperations,
        _ListOperations,
        _TodoOperations {
  SchedulingService({
    required ScheduleEventDao events,
    required ReminderDao reminders,
    required TodoItemDao todos,
    SchedulingTime? time,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _events = events, // ignore: prefer_initializing_formals
       _reminders = reminders, // ignore: prefer_initializing_formals
       _todos = todos, // ignore: prefer_initializing_formals
       _lists = todos.attachedDatabase.todoListDao,
       _time = time ?? SchedulingTime(),
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  /// The longest accepted title.
  static const int maxTitleLength = 200;

  /// The longest accepted name of a to-do list.
  static const int maxListNameLength = 100;

  /// The largest accepted agenda limit.
  static const int maxLimit = UpcomingAgenda.maxLimit;

  /// The longest accepted time between a reminder and its event.
  static const maxReminderLead = Duration(days: 28);

  /// When a reminder of an all-day event counts from, on its first day.
  static const allDayReminderHour = 9;

  @override
  final ScheduleEventDao _events;
  @override
  final ReminderDao _reminders;
  @override
  final TodoItemDao _todos;
  @override
  final TodoListDao _lists;
  @override
  final SchedulingTime _time;
  @override
  final Uuid _uuid;
  @override
  final DateTime Function() _clock;

  /// Returns the bounded upcoming agenda.
  ///
  /// See [UpcomingAgenda.build] for the range, ordering and limit rules.
  Future<List<UpcomingItem>> getUpcoming({
    DateTime? from,
    DateTime? to,
    int limit = 100,
  }) {
    return _agenda.build(from: from, to: to, limit: limit);
  }

  /// Returns every occurrence in `[from, to)`, at most 90 days, past ones too.
  Future<List<UpcomingItem>> getCalendar(DateTime from, DateTime to) =>
      _agenda.buildRange(from, to);

  /// Returns the reminders that were due by now and never alerted.
  ///
  /// A reminder counts as alerted once it is marked delivered, so settle the
  /// deliveries first with `ReminderNotificationService.settleDelivered`.
  Future<List<UpcomingItem>> getMissedReminders({DateTime? now}) =>
      _agenda.missedReminders(now ?? _clock());

  UpcomingAgenda get _agenda => UpcomingAgenda(
    events: _events,
    reminders: _reminders,
    todos: _todos,
    time: _time,
    clock: _clock,
  );
}
