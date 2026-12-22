import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/scheduling/scheduling_service.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../models/planner_item.dart';
import '../utils/planner_display.dart';

/// The current time for the Planner, injectable so tests stay deterministic.
final plannerClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

bool _timeZonesReady = false;

/// Loads the time-zone database that [SchedulingService] needs for recurrence.
///
/// Startup should do this once (and set the device zone); the guarded call
/// keeps the Planner usable until that happens. It is idempotent.
void _ensureTimeZones() {
  if (_timeZonesReady) return;
  tzdata.initializeTimeZones();
  _timeZonesReady = true;
}

/// Scheduling business rules over the shared database.
final plannerServiceProvider = Provider<SchedulingService>((ref) {
  _ensureTimeZones();
  final database = ref.watch(appDatabaseProvider);
  return SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
    clock: ref.watch(plannerClockProvider),
  );
});

/// The bounded upcoming agenda and the open to-dos it cannot show.
class PlannerAgendaData {
  const PlannerAgendaData({required this.upcoming, required this.undatedTodos});

  /// Event occurrences, reminders and dated to-dos, soonest first.
  final List<UpcomingItem> upcoming;

  /// Open to-dos without a due date, which the agenda excludes by design.
  final List<TodoItem> undatedTodos;
}

/// Everything the Planner list shows.
///
/// The agenda comes from [SchedulingService]. The undated to-dos are a plain,
/// read-only DAO query because the service exposes no listing for them and
/// they would otherwise be unreachable from the interface.
final plannerAgendaProvider = FutureProvider.autoDispose<PlannerAgendaData>((
  ref,
) async {
  final service = ref.watch(plannerServiceProvider);
  final todoDao = ref.watch(appDatabaseProvider).todoItemDao;

  final upcoming = await service.getUpcoming(limit: SchedulingService.maxLimit);
  final activeTodos = await todoDao.getActiveTodos();
  final undatedTodos = activeTodos
      .where((todo) => todo.dueAt == null && todo.completedAt == null)
      .toList();
  return PlannerAgendaData(upcoming: upcoming, undatedTodos: undatedTodos);
});

/// The visible filter of the Planner list.
class PlannerFilterController extends Notifier<PlannerFilter> {
  @override
  PlannerFilter build() => PlannerFilter.all;

  void select(PlannerFilter filter) => state = filter;
}

final plannerFilterProvider =
    NotifierProvider<PlannerFilterController, PlannerFilter>(
      PlannerFilterController.new,
    );

/// The Planner's write side.
///
/// Every mutation goes through [SchedulingService], then refreshes the list.
/// Failures propagate to the caller, which shows a safe message.
class PlannerController {
  PlannerController(this._ref);

  final Ref _ref;

  SchedulingService get _service => _ref.read(plannerServiceProvider);

  /// Creates or updates the item described by [draft].
  Future<void> save(PlannerDraft draft) async {
    if (draft.isEditing) {
      await _update(draft);
    } else {
      await _create(draft);
    }
    _refresh();
  }

  Future<void> _create(PlannerDraft draft) async {
    switch (draft.kind) {
      case UpcomingKind.event:
        final start = draft.at!;
        await _service.createEvent(
          title: draft.title,
          startAt: start,
          endAt: draft.endAt ?? start,
          recurrenceRule: draft.recurrenceRule,
        );
      case UpcomingKind.reminder:
        await _service.createReminder(title: draft.title, triggerAt: draft.at!);
      case UpcomingKind.todo:
        await _service.createTodo(title: draft.title, dueAt: draft.at);
    }
  }

  Future<void> _update(PlannerDraft draft) async {
    final id = draft.id!;
    switch (draft.kind) {
      case UpcomingKind.event:
        await _service.updateEvent(
          id,
          title: draft.title,
          startAt: draft.at,
          endAt: draft.endAt,
        );
      case UpcomingKind.reminder:
        await _service.updateReminder(
          id,
          title: draft.title,
          triggerAt: draft.at,
        );
      case UpcomingKind.todo:
        await _service.updateTodo(id, title: draft.title, dueAt: draft.at);
    }
  }

  Future<void> completeTodo(String id) async {
    await _service.completeTodo(id);
    _refresh();
  }

  Future<void> reopenTodo(String id) async {
    await _service.reopenTodo(id);
    _refresh();
  }

  /// Soft-deletes the item behind [entry], with its linked reminders.
  Future<void> delete(PlannerEntry entry) async {
    switch (entry.kind) {
      case UpcomingKind.event:
        await _service.deleteEvent(entry.sourceId);
      case UpcomingKind.reminder:
        await _service.deleteReminder(entry.sourceId);
      case UpcomingKind.todo:
        await _service.deleteTodo(entry.sourceId);
    }
    _refresh();
  }

  /// Reads the current row behind [entry] for the edit sheet.
  ///
  /// Returns null when the item no longer exists, so the page can show a safe
  /// "no longer available" message instead of an error.
  Future<PlannerDraft?> loadDraft(PlannerEntry entry) async {
    switch (entry.kind) {
      case UpcomingKind.event:
        final event = await _service.getEvent(entry.sourceId);
        if (event == null) return null;
        return PlannerDraft(
          kind: UpcomingKind.event,
          id: event.id,
          title: event.title,
          at: event.startAt.toLocal(),
          endAt: event.endAt.toLocal(),
          recurrenceRule: event.recurrenceRule,
        );
      case UpcomingKind.reminder:
        final reminder = await _service.getReminder(entry.sourceId);
        if (reminder == null) return null;
        return PlannerDraft(
          kind: UpcomingKind.reminder,
          id: reminder.id,
          title: reminder.title ?? '',
          at: reminder.triggerAt.toLocal(),
          parentTitle: entry.subtitle,
        );
      case UpcomingKind.todo:
        final todo = await _service.getTodo(entry.sourceId);
        if (todo == null) return null;
        return PlannerDraft(
          kind: UpcomingKind.todo,
          id: todo.id,
          title: todo.title,
          at: todo.dueAt?.toLocal(),
        );
    }
  }

  void _refresh() {
    _ref.invalidate(plannerAgendaProvider);
  }
}

final plannerControllerProvider = Provider<PlannerController>(
  PlannerController.new,
);
