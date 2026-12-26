part of 'scheduling_service.dart';

/// Shared state and validation for the [SchedulingService] operations.
mixin _SchedulingCore {
  ScheduleEventDao get _events;
  ReminderDao get _reminders;
  TodoItemDao get _todos;
  Uuid get _uuid;
  DateTime Function() get _clock;
  DomainDataChangePublisher? get _onChanged;

  void _publishPlannerChange(
    DomainDataOperation operation, [
    String? targetId,
  ]) {
    _onChanged?.call(
      DomainDataChange(
        category: DomainDataCategory.planner,
        operation: operation,
        targetId: targetId,
      ),
    );
  }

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

  Future<TodoItem> _requireTodoRow(String id) async {
    final todo = await _todos.findById(id);
    if (todo == null) {
      throw StateError('Failed to read back todo $id');
    }
    return todo;
  }
}
