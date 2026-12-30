import '../../../core/database/app_database.dart';
import '../../../core/scheduling/event_details.dart';
import '../../../core/scheduling/upcoming_agenda.dart';

/// One row of the Planner list.
///
/// It is a display-only view of a scheduling source: an agenda occurrence, an
/// overdue to-do, or an open to-do without a due date (shown under "Anytime",
/// so [at] is null).
class PlannerEntry {
  const PlannerEntry({
    required this.key,
    required this.kind,
    required this.sourceId,
    required this.title,
    this.subtitle,
    this.at,
    this.endAt,
    this.firstDay,
    this.lastDay,
    this.color,
    this.location,
    this.isRecurring = false,
  });

  factory PlannerEntry.fromUpcoming(UpcomingItem item) {
    return PlannerEntry(
      key: item.key,
      kind: item.kind,
      sourceId: item.sourceId,
      title: item.title,
      subtitle: item.subtitle,
      at: item.at,
      endAt: item.endAt,
      firstDay: item.firstDay,
      lastDay: item.lastDay,
      color: item.color,
      location: item.location,
      isRecurring: item.isRecurring,
    );
  }

  /// An open to-do outside the agenda: [at] is its past due instant when it
  /// is overdue, and null for an undated to-do under "Anytime".
  factory PlannerEntry.fromTodo(TodoItem todo) {
    return PlannerEntry(
      key: 'todo:${todo.id}',
      kind: UpcomingKind.todo,
      sourceId: todo.id,
      title: todo.title,
      at: todo.dueAt,
    );
  }

  /// Stable identity of this row.
  final String key;

  /// What produced this row.
  final UpcomingKind kind;

  /// The id of the event, reminder or to-do behind this row.
  final String sourceId;

  /// The display title.
  final String title;

  /// Extra context, such as the parent title of a linked reminder.
  final String? subtitle;

  /// The UTC instant of this row, or null for an undated to-do.
  final DateTime? at;

  /// The end of an event occurrence, in UTC.
  final DateTime? endAt;

  /// The first and last date of an all-day event, as UTC midnights.
  final DateTime? firstDay;
  final DateTime? lastDay;

  bool get allDay => firstDay != null;

  final EventColor? color;
  final String? location;

  /// Whether an event is part of a series.
  final bool isRecurring;
}

/// The values of the create/edit item sheet.
///
/// [id] is null when the sheet creates a new item. [at] is the event start, the
/// reminder trigger or the to-do due instant, in local time; it is null for an
/// undated to-do. For an all-day event [at] and [endAt] are its first and last
/// day, as local midnights.
class PlannerDraft {
  const PlannerDraft({
    required this.kind,
    this.id,
    required this.title,
    this.at,
    this.endAt,
    this.recurrenceRule,
    this.parentTitle,
    this.clearDueAt = false,
    this.allDay = false,
    this.location,
    this.color,
    this.reminderLead,
    this.isReminderChanged = false,
    this.listId,
    this.isListChanged = false,
  });

  final UpcomingKind kind;
  final String? id;
  final String title;
  final DateTime? at;
  final DateTime? endAt;
  final String? recurrenceRule;

  /// Explicitly clears a to-do's due date, because a null [at] otherwise
  /// means "leave it unchanged".
  final bool clearDueAt;

  final bool allDay;
  final String? location;
  final EventColor? color;

  /// How long before the event it alerts, or null for no reminder.
  final Duration? reminderLead;

  /// Whether [reminderLead] was chosen anew. Otherwise the reminder of an
  /// existing event stays as it is.
  final bool isReminderChanged;

  /// The parent item of a linked reminder, for context in the sheet.
  final String? parentTitle;

  /// The list of a to-do, or null for none.
  final String? listId;

  /// Whether [listId] was chosen anew. Otherwise an existing to-do stays in
  /// its list.
  final bool isListChanged;

  bool get isEditing => id != null;
}
