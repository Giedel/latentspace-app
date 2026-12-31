import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../../../core/database/app_database.dart';
import '../../../core/notifications/reminder_notification_service.dart';
import '../../../core/scheduling/event_details.dart';
import '../../../core/scheduling/scheduling_service.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/services/service_providers.dart';
import '../models/planner_item.dart';
import '../utils/planner_display.dart';

/// The current time for the Planner, injectable so tests stay deterministic.
final plannerClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// The bounded upcoming agenda and the open to-dos it cannot show.
class PlannerAgendaData {
  const PlannerAgendaData({
    required this.upcoming,
    required this.overdueTodos,
    required this.laterTodos,
    required this.undatedTodos,
    this.missedReminders = const [],
  });

  /// Splits the open to-dos against what the bounded [upcoming] agenda shows.
  ///
  /// The agenda covers only `[now, now + maxDays]` and at most `maxLimit`
  /// items, so a dated to-do can be open and still absent from it. Such a todo
  /// is kept under [laterTodos] instead of disappearing: the Planner list is
  /// the only to-do UI.
  factory PlannerAgendaData.from({
    required List<UpcomingItem> upcoming,
    required List<TodoItem> openTodos,
    required DateTime now,
    List<UpcomingItem> missedReminders = const [],
  }) {
    final shownTodoIds = <String>{
      for (final item in upcoming)
        if (item.kind == UpcomingKind.todo) item.sourceId,
    };
    final overdue = <TodoItem>[];
    final later = <TodoItem>[];
    final undated = <TodoItem>[];
    for (final todo in openTodos) {
      final dueAt = todo.dueAt;
      if (dueAt == null) {
        undated.add(todo);
      } else if (dueAt.isBefore(now)) {
        overdue.add(todo);
      } else if (!shownTodoIds.contains(todo.id)) {
        later.add(todo);
      }
    }
    overdue.sort(_byDueDate);
    later.sort(_byDueDate);
    undated.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return PlannerAgendaData(
      upcoming: upcoming,
      overdueTodos: overdue,
      laterTodos: later,
      undatedTodos: undated,
      missedReminders: missedReminders,
    );
  }

  /// Event occurrences, reminders and dated to-dos, soonest first.
  final List<UpcomingItem> upcoming;

  /// Reminders that were due and never alerted, oldest first.
  final List<UpcomingItem> missedReminders;

  /// Open to-dos whose due date has passed, oldest first.
  final List<TodoItem> overdueTodos;

  /// Dated open to-dos the bounded agenda does not show, soonest first.
  final List<TodoItem> laterTodos;

  /// Open to-dos without a due date, oldest first.
  final List<TodoItem> undatedTodos;

  static int _byDueDate(TodoItem a, TodoItem b) {
    final byDue = a.dueAt!.compareTo(b.dueAt!);
    return byDue != 0 ? byDue : a.id.compareTo(b.id);
  }
}

/// Everything the Planner list shows.
///
/// The agenda and the open to-dos come from [SchedulingService]; the to-dos
/// are split into overdue, later and undated entries because the agenda only
/// covers `[now, now + 90 days]`, drops items past its limit and skips undated
/// items by design.
final plannerAgendaProvider = FutureProvider.autoDispose<PlannerAgendaData>((
  ref,
) async {
  ref.reloadWhenChanged(
    (database) => [
      database.scheduleEvents,
      database.todoItems,
      database.reminders,
    ],
  );
  final service = ref.watch(schedulingServiceProvider);
  final now = ref.watch(plannerClockProvider)();

  // The agenda and the to-do split must share one "now", so the range is
  // anchored on the Planner clock instead of the service's write clock.
  final upcoming = await service.getUpcoming(
    from: now,
    limit: SchedulingService.maxLimit,
  );
  final openTodos = await service.listOpenTodos();
  try {
    await ref.watch(reminderNotificationServiceProvider).settleDelivered();
  } catch (error) {
    // At worst a reminder that did alert is listed as missed for a while.
    debugPrint('Delivered reminders could not be settled: $error');
  }
  final missed = await service.getMissedReminders(now: now);
  return PlannerAgendaData.from(
    upcoming: upcoming,
    openTodos: openTodos,
    now: now,
    missedReminders: missed,
  );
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
/// Scheduling failures propagate to the caller, which shows a safe message.
/// Reminder notifications are updated afterwards with the same rules as the
/// agent tools, but a notification failure never escapes: it is logged and
/// the committed Planner result stays.
class PlannerController {
  PlannerController(this._ref);

  final Ref _ref;

  SchedulingService get _service => _ref.read(schedulingServiceProvider);

  ReminderNotificationService get _notifications =>
      _ref.read(reminderNotificationServiceProvider);

  /// Creates or updates the item described by [draft].
  ///
  /// For a reminder, returns whether it will alert, or null when that could
  /// not be found out.
  /// Saves [draft] and also returns the saved record id so callers can link it
  /// to a checklist note.
  Future<({ReminderAlert? alert, String? id})> saveWithId(
    PlannerDraft draft,
  ) async {
    final result = draft.isEditing
        ? (alert: await _update(draft), id: draft.id)
        : await _createWithId(draft);
    _refresh();
    return result;
  }

  Future<ReminderAlert?> save(PlannerDraft draft) async =>
      (await saveWithId(draft)).alert;

  Future<({ReminderAlert? alert, String? id})> _createWithId(
    PlannerDraft draft,
  ) async {
    switch (draft.kind) {
      case UpcomingKind.event:
        final start = draft.at!;
        final event = await _service.createEvent(
          title: draft.title,
          startAt: start,
          endAt: draft.endAt ?? start,
          recurrenceRule: draft.recurrenceRule,
          allDay: draft.allDay,
          location: draft.location,
          color: draft.color,
          reminderLead: draft.reminderLead,
        );
        return (
          alert: draft.reminderLead != null ? await _alertFor(event.id) : null,
          id: event.id,
        );
      case UpcomingKind.reminder:
        final reminder = await _service.createReminder(
          title: draft.title,
          triggerAt: draft.at!,
        );
        return (
          alert: await _notify(
            () => _notifications.handleReminderChanged(
              reminder.id,
              userInitiated: true,
            ),
          ),
          id: reminder.id,
        );
      case UpcomingKind.todo:
        final todo = await _service.createTodo(
          title: draft.title,
          dueAt: draft.at,
          listId: draft.listId,
        );
        return (alert: null, id: todo.id);
    }
  }

  Future<ReminderAlert?> _update(PlannerDraft draft) async {
    final id = draft.id!;
    switch (draft.kind) {
      case UpcomingKind.event:
        await _service.updateEvent(
          id,
          title: draft.title,
          startAt: draft.at,
          endAt: draft.endAt,
          allDay: draft.allDay,
          location: draft.location ?? '',
          color: draft.color,
        );
        if (draft.isReminderChanged) {
          await _service.setEventReminder(id, draft.reminderLead);
        }
        // Linked reminders may show the parent title, so re-derive them.
        await _notify(_notifications.reconcile);
        if (draft.isReminderChanged && draft.reminderLead != null) {
          return _alertFor(id);
        }
      case UpcomingKind.reminder:
        await _service.updateReminder(
          id,
          title: draft.title,
          triggerAt: draft.at,
        );
        return _notify(
          () => _notifications.handleReminderChanged(id, userInitiated: true),
        );
      case UpcomingKind.todo:
        await _service.updateTodo(
          id,
          title: draft.title,
          dueAt: draft.at,
          clearDueAt: draft.clearDueAt,
          listId: draft.isListChanged ? draft.listId : null,
          clearList: draft.isListChanged && draft.listId == null,
        );
        // Linked reminders may show the parent title, so re-derive them.
        await _notify(_notifications.reconcile);
    }
    return null;
  }

  /// Schedules the new reminder of an event and says whether it will alert.
  Future<ReminderAlert?> _alertFor(String eventId) =>
      _notify<ReminderAlert?>(() async {
        final reminder = await _service.nextEventReminder(eventId);
        return reminder == null
            ? null
            : await _notifications.handleReminderChanged(
                reminder.id,
                userInitiated: true,
              );
      });

  Future<void> completeTodo(String id) async {
    await _service.completeTodo(id);
    // Completion disables the linked reminders, so the platform state is
    // re-derived instead of tracking each reminder id.
    await _notify(_notifications.reconcile);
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
        // The linked reminders were disabled with the event.
        await _notify(_notifications.reconcile);
      case UpcomingKind.reminder:
        await _service.deleteReminder(entry.sourceId);
        await _notify(
          () => _notifications.handleReminderChanged(
            entry.sourceId,
            userInitiated: true,
          ),
        );
      case UpcomingKind.todo:
        await _service.deleteTodo(entry.sourceId);
        // The linked reminders were disabled with the to-do.
        await _notify(_notifications.reconcile);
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
          at: event.allDay
              ? _localDay(event.firstDay)
              : event.startAt.toLocal(),
          endAt: event.allDay
              ? _localDay(event.lastDay)
              : event.endAt.toLocal(),
          recurrenceRule: event.recurrenceRule,
          allDay: event.allDay,
          location: event.location,
          color: EventColor.tryParse(event.color),
          reminderLead: await _service.eventReminderLead(event.id),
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
          listId: await _activeListId(todo.listId),
        );
    }
  }

  /// Null when the list was deleted, because its to-dos are then in none.
  Future<String?> _activeListId(String? id) async =>
      id == null ? null : (await _service.getList(id))?.id;

  static DateTime _localDay(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  /// Updates the platform notifications without failing the Planner action.
  ///
  /// The Planner mutation is already committed when this runs, so a platform
  /// failure must not surface as an error or undo the UI outcome. The next
  /// reconcile (startup or resume) repairs any missed notification.
  Future<T?> _notify<T>(Future<T> Function() update) async {
    try {
      return await update();
    } catch (error, stackTrace) {
      debugPrint('Reminder notification update failed: $error\n$stackTrace');
      return null;
    }
  }

  void _refresh() {
    _ref.invalidate(plannerAgendaProvider);
  }
}

final plannerControllerProvider = Provider<PlannerController>(
  PlannerController.new,
);
