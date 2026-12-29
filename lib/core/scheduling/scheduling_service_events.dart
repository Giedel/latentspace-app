part of 'scheduling_service.dart';

/// Event operations of [SchedulingService].
mixin _EventOperations on _SchedulingCore {
  /// Creates a validated event and returns the stored row.
  ///
  /// [startAt] and [endAt] are stored as UTC instants. An end before the start
  /// and an unsupported [recurrenceRule] are rejected.
  Future<ScheduleEvent> createEvent({
    required String title,
    String? description,
    String? location,
    required DateTime startAt,
    required DateTime endAt,
    String? recurrenceRule,
  }) async {
    final resolvedTitle = _validateTitle(title);
    final start = startAt.toUtc();
    final end = endAt.toUtc();
    if (end.isBefore(start)) {
      throw const SchedulingValidationException(
        'Event end must not be before its start',
      );
    }
    if (recurrenceRule != null) {
      RecurrenceRule.parse(recurrenceRule);
    }

    final now = _clock();
    final id = _uuid.v4();
    await _events.insertEvent(
      ScheduleEventsCompanion.insert(
        id: id,
        title: resolvedTitle,
        description: Value(description),
        location: Value(location),
        startAt: start,
        endAt: end,
        recurrenceRule: Value(recurrenceRule),
        createdAt: now,
        updatedAt: now,
      ),
    );
    return _requireEventRow(id);
  }

  /// Returns the active event, or null when it is missing or deleted.
  Future<ScheduleEvent?> getEvent(String id) async {
    final event = await _events.findById(id);
    if (event == null || event.deletedAt != null) return null;
    return event;
  }

  /// Lists active events, soonest start first.
  Future<List<ScheduleEvent>> listActiveEvents({int? limit}) async {
    if (limit != null) _validateLimit(limit);
    return _events.getActiveEvents(limit: limit);
  }

  /// Finds active events by the words someone used, or by id.
  Future<WordMatches<ScheduleEvent>> findEvents(String words) async {
    final byId = await getEvent(words.trim());
    if (byId != null) return (items: [byId], isCertain: true);
    return WordMatcher.find(
      await _events.getActiveEvents(),
      words,
      textOf: (event) => '${event.title} ${event.location ?? ''}',
      dayOf: (event) => event.startAt.toLocal(),
      today: _clock().toLocal(),
      kindWords: const {'event', 'appointment', 'meeting', 'schedule'},
    );
  }

  /// Updates the active event and returns the stored row.
  ///
  /// A null argument leaves that field unchanged, so this version cannot clear
  /// an optional field. The resulting start/end pair is validated even when
  /// only one of them changes.
  Future<ScheduleEvent> updateEvent(
    String id, {
    String? title,
    String? description,
    String? location,
    DateTime? startAt,
    DateTime? endAt,
    String? recurrenceRule,
  }) async {
    final event = await _requireActiveEvent(id);
    final resolvedTitle = title == null ? null : _validateTitle(title);
    final start = startAt?.toUtc() ?? event.startAt;
    // An event that only gets a new start keeps its length.
    final end =
        endAt?.toUtc() ?? start.add(event.endAt.difference(event.startAt));
    if (end.isBefore(start)) {
      throw const SchedulingValidationException(
        'Event end must not be before its start',
      );
    }
    if (recurrenceRule != null) {
      RecurrenceRule.parse(recurrenceRule);
    }

    final rows = await _events.updateEvent(
      id,
      title: resolvedTitle == null
          ? const Value.absent()
          : Value(resolvedTitle),
      description: description == null
          ? const Value.absent()
          : Value(description),
      location: location == null ? const Value.absent() : Value(location),
      startAt: startAt == null ? const Value.absent() : Value(start),
      endAt: startAt == null && endAt == null
          ? const Value.absent()
          : Value(end),
      recurrenceRule: recurrenceRule == null
          ? const Value.absent()
          : Value(recurrenceRule),
      updatedAt: _clock(),
    );
    if (rows != 1) {
      throw SchedulingValidationException('Event $id could not be updated');
    }
    return _requireEventRow(id);
  }

  /// Soft-deletes the event and its linked active reminders.
  ///
  /// Throws [SchedulingValidationException] when the event is missing or
  /// already deleted.
  Future<void> deleteEvent(String id) async {
    await _requireActiveEvent(id);
    final now = _clock();
    await _events.transaction(() async {
      final rows = await _events.softDeleteEvent(id, deletedAt: now);
      if (rows != 1) {
        throw SchedulingValidationException('Event $id could not be deleted');
      }
      for (final reminder in await _reminders.getRemindersForEvent(id)) {
        await _reminders.softDeleteReminder(reminder.id, deletedAt: now);
      }
    });
  }

  /// Restores a soft-deleted event.
  ///
  /// Only the event itself is restored; reminders that were disabled with it
  /// stay disabled. Throws [SchedulingValidationException] when the event is
  /// missing or not deleted.
  Future<void> restoreEvent(String id) async {
    final event = await _events.findById(id);
    if (event == null || event.deletedAt == null) {
      throw SchedulingValidationException('Event $id was not found');
    }
    final rows = await _events.restoreEvent(id, updatedAt: _clock());
    if (rows != 1) {
      throw SchedulingValidationException('Event $id could not be restored');
    }
  }

  /// Erases a soft-deleted event for good, with its deleted reminders.
  ///
  /// Throws [SchedulingValidationException] when it is missing or not deleted.
  Future<void> eraseEvent(String id) async {
    await _events.transaction(() async {
      await _reminders.permanentlyDeleteRemindersOf(eventId: id);
      if (await _events.permanentlyDeleteEvent(id) != 1) {
        throw SchedulingValidationException('Event $id was not found');
      }
    });
  }
}
