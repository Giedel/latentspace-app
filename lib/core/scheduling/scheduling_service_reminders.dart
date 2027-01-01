part of 'scheduling_service.dart';

/// Reminder operations of [SchedulingService].
mixin _ReminderOperations on _SchedulingCore {
  /// Creates a validated reminder and returns the stored row.
  ///
  /// The reminder needs a title or exactly one active parent (event xor todo).
  /// [triggerAt] is stored as a UTC instant. Throws [PastReminderException]
  /// when it is not in the future.
  Future<Reminder> createReminder({
    String? id,
    String? title,
    required DateTime triggerAt,
    String? eventId,
    String? todoId,
  }) async {
    final resolvedTitle = _normalizeOptionalTitle(title);
    await _validateReminderTarget(
      title: resolvedTitle,
      eventId: eventId,
      todoId: todoId,
    );

    final now = _clock();
    if (!triggerAt.isAfter(now)) throw const PastReminderException();
    final newId = id ?? _uuid.v4();
    return _reminders.transaction(() async {
      await _reminders.insertReminder(
        RemindersCompanion.insert(
          id: newId,
          title: Value(resolvedTitle),
          triggerAt: triggerAt.toUtc(),
          eventId: Value(eventId),
          todoId: Value(todoId),
          createdAt: now,
          updatedAt: now,
        ),
      );
      return _requireReminderRow(newId);
    });
  }

  /// Returns the active reminder, or null when it is missing or deleted.
  Future<Reminder?> getReminder(String id) async {
    final reminder = await _reminders.findById(id);
    if (reminder == null || reminder.deletedAt != null) return null;
    return reminder;
  }

  /// Finds pending reminders by the words someone used, or by id.
  Future<WordMatches<Reminder>> findReminders(String words) async {
    final byId = await getReminder(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    return WordMatcher.find(
      await _reminders.getPendingReminders(),
      words,
      textOf: (reminder) => reminder.title ?? '',
      dayOf: (reminder) => reminder.triggerAt.toLocal(),
      today: _clock().toLocal(),
      kindWords: const {'reminder', 'remind', 'me', 'alarm'},
    );
  }

  /// Updates the active reminder and returns the stored row.
  ///
  /// A null argument leaves that field unchanged. The merged parent links must
  /// still be a valid event xor todo target. Throws [PastReminderException]
  /// when [triggerAt] moves the reminder to a time that is not in the future;
  /// an old reminder can keep its time while other fields change.
  Future<Reminder> updateReminder(
    String id, {
    String? title,
    DateTime? triggerAt,
    String? eventId,
    String? todoId,
  }) async {
    final reminder = await _requireActiveReminder(id);
    final resolvedTitle = title == null ? null : _normalizeOptionalTitle(title);
    final now = _clock();
    if (triggerAt != null &&
        !triggerAt.isAtSameMomentAs(reminder.triggerAt) &&
        !triggerAt.isAfter(now)) {
      throw const PastReminderException();
    }
    if (eventId != null && todoId != null) {
      throw const SchedulingValidationException(
        'A reminder links to an event or a todo, not both',
      );
    }
    if (eventId != null) await _requireActiveEvent(eventId);
    if (todoId != null) await _requireActiveTodo(todoId);

    final finalTitle = title == null ? reminder.title : resolvedTitle;
    final finalEventId = eventId ?? reminder.eventId;
    final finalTodoId = todoId ?? reminder.todoId;
    if (finalEventId != null && finalTodoId != null) {
      throw const SchedulingValidationException(
        'A reminder links to an event or a todo, not both',
      );
    }
    if (finalTitle == null && finalEventId == null && finalTodoId == null) {
      throw const SchedulingValidationException(
        'A reminder needs a title or exactly one parent',
      );
    }

    return _reminders.transaction(() async {
      final rows = await _reminders.updateReminder(
        id,
        title: title == null ? const Value.absent() : Value(resolvedTitle),
        triggerAt: triggerAt == null
            ? const Value.absent()
            : Value(triggerAt.toUtc()),
        eventId: eventId == null ? const Value.absent() : Value(eventId),
        todoId: todoId == null ? const Value.absent() : Value(todoId),
        updatedAt: now,
      );
      if (rows != 1) {
        throw SchedulingValidationException(
          'Reminder $id could not be updated',
        );
      }
      return _requireReminderRow(id);
    });
  }

  /// Lists every active reminder: those still to alert, then those that did.
  Future<List<Reminder>> listActiveReminders() async => [
    ...await _reminders.getPendingReminders(),
    ...await _reminders.getDeliveredReminders(),
  ];

  /// Soft-deletes the active reminder.
  ///
  /// Throws [SchedulingValidationException] when the reminder is missing or
  /// already deleted.
  Future<void> deleteReminder(String id) async {
    await _requireActiveReminder(id);
    final rows = await _reminders.softDeleteReminder(id, deletedAt: _clock());
    if (rows != 1) {
      throw SchedulingValidationException('Reminder $id could not be deleted');
    }
  }

  /// Restores a soft-deleted reminder.
  ///
  /// Throws [SchedulingValidationException] when the reminder is missing or
  /// not deleted. A still-deleted parent is not restored or checked here; the
  /// upcoming agenda skips such a reminder.
  Future<void> restoreReminder(String id) async {
    final reminder = await _reminders.findById(id);
    if (reminder == null || reminder.deletedAt == null) {
      throw SchedulingValidationException('Reminder $id was not found');
    }
    final rows = await _reminders.restoreReminder(id, updatedAt: _clock());
    if (rows != 1) {
      throw SchedulingValidationException('Reminder $id could not be restored');
    }
  }

  /// Erases a soft-deleted reminder for good.
  ///
  /// Throws [SchedulingValidationException] when it is missing or not deleted.
  Future<void> eraseReminder(String id) async {
    if (await _reminders.permanentlyDeleteReminder(id) != 1) {
      throw SchedulingValidationException('Reminder $id was not found');
    }
  }

  Future<void> _validateReminderTarget({
    required String? title,
    required String? eventId,
    required String? todoId,
  }) async {
    if (eventId != null && todoId != null) {
      throw const SchedulingValidationException(
        'A reminder links to an event or a todo, not both',
      );
    }
    if (title == null && eventId == null && todoId == null) {
      throw const SchedulingValidationException(
        'A reminder needs a title or exactly one parent',
      );
    }
    if (eventId != null) await _requireActiveEvent(eventId);
    if (todoId != null) await _requireActiveTodo(todoId);
  }
}
