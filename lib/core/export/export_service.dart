import 'dart:convert';

import '../database/app_database.dart';
import '../finance/finance_service.dart';
import '../memory/memory_models.dart';
import '../memory/memory_service.dart';
import '../notes/note_document.dart';
import '../notes/notes_service.dart';
import '../scheduling/event_details.dart';
import '../scheduling/scheduling_service.dart';

/// A finished export and what it left out.
class DataExport {
  const DataExport({
    required this.fileName,
    required this.json,
    required this.privateMemoriesLeftOut,
  });

  final String fileName;
  final String json;

  /// How many sensitive memories are not in [json].
  final int privateMemoriesLeftOut;
}

/// Writes the user's data as JSON that other programs can read.
///
/// Format rules, kept stable within one [formatVersion]:
/// - times are UTC in ISO 8601; a transaction has a plain date, and so has an
///   all-day event, which has no times;
/// - amounts are whole minor units, such as cents, next to their currency;
/// - deleted and expired items are left out;
/// - an unset value is `null`, never missing.
class ExportService {
  ExportService({
    required this._database,
    required this._notes,
    required this._scheduling,
    required this._finance,
    required this._memory,
    this._clock = DateTime.now,
  });

  static const formatName = 'latentspace-export';
  static const formatVersion = 2;

  final AppDatabase _database;
  final NotesService _notes;
  final SchedulingService _scheduling;
  final FinanceService _finance;
  final MemoryService _memory;
  final DateTime Function() _clock;

  /// Exports everything as it is at one moment.
  ///
  /// Sensitive memories are left out and counted, unless
  /// [includePrivateMemories] is true.
  Future<DataExport> export({bool includePrivateMemories = false}) async {
    final now = _clock().toUtc();
    var leftOut = 0;
    // One transaction, so a change halfway cannot split related items.
    final content = await _database.transaction(() async {
      final memories = await _allMemories();
      final included = [
        for (final hit in memories)
          if (includePrivateMemories ||
              hit.item.sensitivity == MemorySensitivity.normal.wire)
            hit,
      ];
      leftOut = memories.length - included.length;
      final lists = await _scheduling.listTodoLists();
      final categories = await _finance.listActiveCategories();
      return {
        'format': formatName,
        'version': formatVersion,
        'exported_at': now.toIso8601String(),
        'notes': [
          for (final note in await _notes.listActiveNotes()) _note(note),
        ],
        'planner': {
          'events': [
            for (final event in await _scheduling.listActiveEvents())
              _event(event),
          ],
          'todo_lists': [for (final list in lists) _todoList(list)],
          'todos': [
            for (final todo in await _scheduling.listActiveTodos())
              _todo(todo, lists),
          ],
          'reminders': [
            for (final reminder in await _scheduling.listActiveReminders())
              _reminder(reminder),
          ],
        },
        'finances': {
          'categories': [
            for (final category in categories) _category(category),
          ],
          'budgets': [
            for (final budget in await _finance.listActiveBudgets())
              _budget(budget),
          ],
          'bills': [
            for (final bill in await _finance.listActiveBills())
              _bill(bill, categories),
          ],
          'goals': [
            for (final goal in await _finance.listActiveGoals()) _goal(goal),
          ],
          'transactions': [
            for (final transaction in await _finance.listAllTransactions())
              _transaction(transaction),
          ],
        },
        'memories': [for (final hit in included) _memoryEntry(hit)],
        'private_memories_left_out': leftOut,
      };
    });
    return DataExport(
      fileName: 'latentspace-${_day(now)}.json',
      json: const JsonEncoder.withIndent('  ').convert(content),
      privateMemoriesLeftOut: leftOut,
    );
  }

  Future<List<MemoryHit>> _allMemories() async {
    final all = <MemoryHit>[];
    while (true) {
      final page = await _memory.query(
        MemoryQuery(limit: MemoryQuery.maxLimit, offset: all.length),
      );
      all.addAll(page);
      if (page.length < MemoryQuery.maxLimit) return all;
    }
  }

  static Map<String, Object?> _note(Note note) => {
    'id': note.id,
    'title': note.title,
    'content': note.content,
    'markdown': _markdown(note),
    'pinned_at': note.pinnedAt == null ? null : _instant(note.pinnedAt!),
    'created_at': _instant(note.createdAt),
    'updated_at': _instant(note.updatedAt),
  };

  /// The formatted text, or null when the note has none.
  static String? _markdown(Note note) {
    final richContent = note.richContent;
    if (richContent == null) return null;
    try {
      return NoteDocument.fromDelta(richContent).toMarkdown();
    } on FormatException {
      return null;
    }
  }

  static Map<String, Object?> _event(ScheduleEvent event) => {
    'id': event.id,
    'title': event.title,
    'description': event.description,
    'location': event.location,
    'all_day': event.allDay,
    'first_day': event.allDay ? _day(event.firstDay) : null,
    'last_day': event.allDay ? _day(event.lastDay) : null,
    'start_at': event.allDay ? null : _instant(event.startAt),
    'end_at': event.allDay ? null : _instant(event.endAt),
    'color': event.color,
    'recurrence_rule': event.recurrenceRule,
    'created_at': _instant(event.createdAt),
    'updated_at': _instant(event.updatedAt),
  };

  static Map<String, Object?> _todoList(TodoList list) => {
    'id': list.id,
    'name': list.name,
    'created_at': _instant(list.createdAt),
    'updated_at': _instant(list.updatedAt),
  };

  /// A deleted list is not exported, so nothing refers to it either.
  static Map<String, Object?> _todo(TodoItem todo, List<TodoList> lists) => {
    'id': todo.id,
    'title': todo.title,
    'details': todo.details,
    'due_at': _instant(todo.dueAt),
    'list_id': lists.any((list) => list.id == todo.listId) ? todo.listId : null,
    'completed_at': _instant(todo.completedAt),
    'created_at': _instant(todo.createdAt),
    'updated_at': _instant(todo.updatedAt),
  };

  static Map<String, Object?> _reminder(Reminder reminder) => {
    'id': reminder.id,
    'title': reminder.title,
    'trigger_at': _instant(reminder.triggerAt),
    'event_id': reminder.eventId,
    'todo_id': reminder.todoId,
    'delivered_at': _instant(reminder.deliveredAt),
    'created_at': _instant(reminder.createdAt),
    'updated_at': _instant(reminder.updatedAt),
  };

  static Map<String, Object?> _category(FinanceCategory category) => {
    'id': category.id,
    'name': category.name,
    'kind': category.kind,
    'created_at': _instant(category.createdAt),
    'updated_at': _instant(category.updatedAt),
  };

  static Map<String, Object?> _budget(FinanceBudget budget) => {
    'id': budget.id,
    'category_id': budget.categoryId,
    'amount_minor': budget.amountMinor,
    'currency': budget.currency,
    'created_at': _instant(budget.createdAt),
    'updated_at': _instant(budget.updatedAt),
  };

  static Map<String, Object?> _bill(
    FinanceBill bill,
    List<FinanceCategory> categories,
  ) => {
    'id': bill.id,
    'name': bill.name,
    'amount_minor': bill.amountMinor,
    'currency': bill.currency,
    // A deleted category is not exported.
    'category_id': categories.any((item) => item.id == bill.categoryId)
        ? bill.categoryId
        : null,
    'frequency': bill.frequency,
    'first_due_on': _day(bill.firstDueOn),
    'next_due_on': _day(bill.nextDueOn),
    'show_on_calendar': bill.showOnCalendar,
    'created_at': _instant(bill.createdAt),
    'updated_at': _instant(bill.updatedAt),
  };

  static Map<String, Object?> _goal(FinanceGoal goal) => {
    'id': goal.id,
    'name': goal.name,
    'target_minor': goal.targetMinor,
    'saved_minor': goal.savedMinor,
    'currency': goal.currency,
    'target_date': goal.targetDate == null ? null : _day(goal.targetDate!),
    'created_at': _instant(goal.createdAt),
    'updated_at': _instant(goal.updatedAt),
  };

  static Map<String, Object?> _transaction(FinanceTransaction transaction) => {
    'id': transaction.id,
    'kind': transaction.kind,
    'amount_minor': transaction.amountMinor,
    'currency': transaction.currency,
    'category_id': transaction.categoryId,
    'note': transaction.note,
    // Stored as midnight UTC, which stands for a day and not a moment.
    'date': _day(transaction.occurredAt.toUtc()),
    'created_at': _instant(transaction.createdAt),
    'updated_at': _instant(transaction.updatedAt),
  };

  static Map<String, Object?> _memoryEntry(MemoryHit hit) => {
    'id': hit.item.id,
    'kind': hit.item.kind,
    'value': hit.item.value,
    'sensitivity': hit.item.sensitivity,
    'state': hit.item.state,
    'source': hit.item.sourceLabel,
    'tags': hit.tags,
    'expires_at': _instant(hit.item.expiresAt),
    'created_at': _instant(hit.item.createdAt),
    'updated_at': _instant(hit.item.updatedAt),
  };

  static String? _instant(DateTime? value) => value?.toUtc().toIso8601String();

  static String _day(DateTime value) =>
      value.toIso8601String().substring(0, 10);
}
