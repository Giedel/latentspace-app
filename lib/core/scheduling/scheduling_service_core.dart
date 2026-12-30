part of 'scheduling_service.dart';

/// Shared state and validation for the [SchedulingService] operations.
mixin _SchedulingCore {
  ScheduleEventDao get _events;
  ReminderDao get _reminders;
  TodoItemDao get _todos;
  TodoListDao get _lists;
  SchedulingTime get _time;
  Uuid get _uuid;
  DateTime Function() get _clock;

  String _validateTitle(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty || trimmed.length > SchedulingService.maxTitleLength) {
      throw const SchedulingValidationException(
        'Title must contain 1-${SchedulingService.maxTitleLength} characters',
      );
    }
    return trimmed;
  }

  void _validateLimit(int limit) {
    if (limit <= 0 || limit > SchedulingService.maxLimit) {
      throw const SchedulingValidationException(
        'Limit must be between 1 and ${SchedulingService.maxLimit}',
      );
    }
  }

  /// The stored value of optional text: null keeps it and blank clears it.
  Value<String?> _clearable(String? text) => switch (text) {
    null => const Value.absent(),
    _ when text.trim().isEmpty => const Value(null),
    _ => Value(text),
  };

  String? _normalizeOptionalTitle(String? title) {
    if (title == null) return null;
    final trimmed = title.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > SchedulingService.maxTitleLength) {
      throw const SchedulingValidationException(
        'Title must contain 1-${SchedulingService.maxTitleLength} characters',
      );
    }
    return trimmed;
  }

  Future<ScheduleEvent> _requireActiveEvent(String id) async {
    final event = await _events.findById(id);
    if (event == null || event.deletedAt != null) {
      throw SchedulingValidationException('Event $id was not found');
    }
    return event;
  }

  Future<ScheduleEvent> _requireEventRow(String id) async {
    final event = await _events.findById(id);
    if (event == null) {
      throw StateError('Failed to read back event $id');
    }
    return event;
  }

  Future<Reminder> _requireActiveReminder(String id) async {
    final reminder = await _reminders.findById(id);
    if (reminder == null || reminder.deletedAt != null) {
      throw SchedulingValidationException('Reminder $id was not found');
    }
    return reminder;
  }

  Future<Reminder> _requireReminderRow(String id) async {
    final reminder = await _reminders.findById(id);
    if (reminder == null) {
      throw StateError('Failed to read back reminder $id');
    }
    return reminder;
  }

  Future<TodoItem> _requireActiveTodo(String id) async {
    final todo = await _todos.findById(id);
    if (todo == null || todo.deletedAt != null) {
      throw SchedulingValidationException('Todo $id was not found');
    }
    return todo;
  }

  Future<TodoList> _requireActiveList(String id) async {
    final list = await _lists.findById(id);
    if (list == null || list.deletedAt != null) {
      throw SchedulingValidationException('List $id was not found');
    }
    return list;
  }

  Future<TodoItem> _requireTodoRow(String id) async {
    final todo = await _todos.findById(id);
    if (todo == null) {
      throw StateError('Failed to read back todo $id');
    }
    return todo;
  }
}
