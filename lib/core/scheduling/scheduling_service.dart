import 'package:drift/drift.dart' show Value;
import 'package:uuid/uuid.dart';

import '../database/app_database.dart';
import '../database/daos/reminder_dao.dart';
import '../database/daos/schedule_event_dao.dart';
import '../database/daos/todo_item_dao.dart';
import '../data/domain_data_change.dart';
import 'recurrence.dart';
import 'scheduling_errors.dart';
import 'scheduling_time.dart';
import 'upcoming_agenda.dart';

part 'scheduling_service_core.dart';
part 'scheduling_service_events.dart';
part 'scheduling_service_reminders.dart';
part 'scheduling_service_todos.dart';

/// Owns the scheduling business rules above the scheduling DAOs.
///
/// The service validates input, stores every instant in UTC, bounds recurrence
/// expansion, and keeps the parent/reminder lifecycle consistent. Persistence
/// stays in [ScheduleEventDao], [ReminderDao] and [TodoItemDao]; callers never
/// touch the database directly.
///
/// The operations are grouped by domain into [_EventOperations],
/// [_ReminderOperations] and [_TodoOperations], sharing the validation helpers
/// of [_SchedulingCore].
///
/// Invalid input and missing or soft-deleted targets fail with
/// [SchedulingValidationException] carrying a safe message, never a raw
/// database error. Reads return null or an empty list instead.
class SchedulingService
    with
        _SchedulingCore,
        _EventOperations,
        _ReminderOperations,
        _TodoOperations {
  SchedulingService({
    required ScheduleEventDao events,
    required ReminderDao reminders,
    required TodoItemDao todos,
    DomainDataChangePublisher? onChanged,
    SchedulingTime? time,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _events = events, // ignore: prefer_initializing_formals
       _reminders = reminders, // ignore: prefer_initializing_formals
       _todos = todos, // ignore: prefer_initializing_formals
       _onChanged = onChanged,
       _time = time ?? SchedulingTime(),
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  /// The longest accepted title.
  static const int maxTitleLength = 200;

  /// The largest accepted agenda limit.
  static const int maxLimit = UpcomingAgenda.maxLimit;

  @override
  final ScheduleEventDao _events;
  @override
  final ReminderDao _reminders;
  @override
  final TodoItemDao _todos;
  @override
  final DomainDataChangePublisher? _onChanged;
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
    return UpcomingAgenda(
      events: _events,
      reminders: _reminders,
      todos: _todos,
      time: _time,
      clock: _clock,
    ).build(from: from, to: to, limit: limit);
  }
}
