part of 'scheduling_service.dart';

/// Event operations of [SchedulingService].
mixin _EventOperations on _SchedulingCore {
  /// Creates a validated event and returns the stored row.
  ///
  /// [startAt] and [endAt] are stored as UTC instants. With [allDay] they are
  /// the first and the last day instead: only their dates count, and both days
  /// are part of the event. An end before the start and an unsupported
  /// [recurrenceRule] are rejected.
  ///
  /// With [reminderLead] a reminder is added that long before the start; see
  /// [setEventReminder]. When it cannot be added, neither is the event.
  Future<ScheduleEvent> createEvent({
    required String title,
    String? description,
    String? location,
    required DateTime startAt,
    required DateTime endAt,
    String? recurrenceRule,
    bool allDay = false,
    EventColor? color,
    Duration? reminderLead,
  }) async {
    final resolvedTitle = _validateTitle(title);
    final (start, end) = allDay
        ? _wholeDays(startAt, endAt)
        : (startAt.toUtc(), endAt.toUtc());
    _requireOrder(start, end);
    if (recurrenceRule != null) {
      RecurrenceRule.parse(recurrenceRule);
    }

    final now = _clock();
    final id = _uuid.v4();
    return _events.transaction(() async {
      await _events.insertEvent(
        ScheduleEventsCompanion.insert(
          id: id,
          title: resolvedTitle,
          description: Value(description),
          location: Value(location),
          startAt: start,
          endAt: end,
          recurrenceRule: Value(recurrenceRule),
          allDay: Value(allDay),
          color: Value(color?.name),
          createdAt: now,
          updatedAt: now,
        ),
      );
      final event = await _requireEventRow(id);
      if (reminderLead != null) await _addEventReminder(event, reminderLead);
      return event;
    });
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
      dayOf: (event) => event.allDay ? event.startAt : event.startAt.toLocal(),
      today: _clock().toLocal(),
      kindWords: const {'event', 'appointment', 'meeting', 'schedule'},
    );
  }

  /// Updates the active event and returns the stored row.
  ///
  /// A null argument leaves that field unchanged; an empty [description] or
  /// [location] clears it. The resulting start/end pair is validated even when
  /// only one of them changes.
  ///
  /// For an event that is or becomes all-day, [startAt] and [endAt] are its
  /// first and last day, as in [createEvent]. An all-day event that gets a time
  /// needs a [startAt] and lasts an hour unless [endAt] is given.
  ///
  /// Reminders that did not alert yet move with the start. [reminderLead] sets
  /// the next one as [setEventReminder] does.
  Future<ScheduleEvent> updateEvent(
    String id, {
    String? title,
    String? description,
    String? location,
    DateTime? startAt,
    DateTime? endAt,
    String? recurrenceRule,
    bool? allDay,
    EventColor? color,
    Duration? reminderLead,
  }) async {
    final event = await _requireActiveEvent(id);
    final resolvedTitle = title == null ? null : _validateTitle(title);
    final isAllDay = allDay ?? event.allDay;
    final (start, end) = isAllDay
        ? _updatedDays(event, startAt, endAt)
        : _updatedTimes(event, startAt, endAt);
    _requireOrder(start, end);
    if (recurrenceRule != null) {
      RecurrenceRule.parse(recurrenceRule);
    }

    return _events.transaction(() async {
      final now = _clock();
      final rows = await _events.updateEvent(
        id,
        title: resolvedTitle == null
            ? const Value.absent()
            : Value(resolvedTitle),
        description: _clearable(description),
        location: _clearable(location),
        startAt: Value(start),
        endAt: Value(end),
        recurrenceRule: recurrenceRule == null
            ? const Value.absent()
            : Value(recurrenceRule),
        allDay: Value(isAllDay),
        color: color == null ? const Value.absent() : Value(color.name),
        updatedAt: now,
      );
      if (rows != 1) {
        throw SchedulingValidationException('Event $id could not be updated');
      }
      final updated = await _requireEventRow(id);
      final shift = _reminderBase(updated).difference(_reminderBase(event));
      if (shift != Duration.zero) {
        for (final reminder in await _pendingRemindersOf(id)) {
          await _reminders.updateReminder(
            reminder.id,
            triggerAt: Value(reminder.triggerAt.add(shift)),
            updatedAt: now,
          );
        }
      }
      if (reminderLead != null) await setEventReminder(id, reminderLead);
      return updated;
    });
  }

  /// How long before the event its next reminder alerts, or null without one.
  Future<Duration?> eventReminderLead(String id) async {
    final event = await _requireActiveEvent(id);
    final next = await nextEventReminder(id);
    return next == null
        ? null
        : _reminderBase(event).difference(next.triggerAt);
  }

  /// The event's next reminder that did not alert yet, or null.
  Future<Reminder?> nextEventReminder(String id) async =>
      (await _pendingRemindersOf(id)).firstOrNull;

  /// Makes the event alert [lead] before it starts, or not at all when null.
  ///
  /// Only the next reminder that did not alert yet is replaced; others the user
  /// linked to the event stay. An all-day event counts from
  /// [SchedulingService.allDayReminderHour] on its first day. A series alerts
  /// for its first occurrence only. Throws [PastReminderException] when that
  /// moment has passed.
  Future<void> setEventReminder(String id, Duration? lead) async {
    final event = await _requireActiveEvent(id);
    await _events.transaction(() async {
      final next = await nextEventReminder(id);
      if (next != null) {
        if (lead == _reminderBase(event).difference(next.triggerAt)) return;
        await _reminders.softDeleteReminder(next.id, deletedAt: _clock());
      }
      if (lead != null) await _addEventReminder(event, lead);
    });
  }

  Future<void> _addEventReminder(ScheduleEvent event, Duration lead) async {
    if (lead.isNegative || lead > SchedulingService.maxReminderLead) {
      throw const SchedulingValidationException(
        'A reminder must be at most 28 days before its event',
      );
    }
    final triggerAt = _reminderBase(event).subtract(lead);
    final now = _clock();
    if (!triggerAt.isAfter(now)) throw const PastReminderException();
    await _reminders.insertReminder(
      RemindersCompanion.insert(
        id: _uuid.v4(),
        triggerAt: triggerAt.toUtc(),
        eventId: Value(event.id),
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Reminders of the event that did not alert yet, soonest first.
  Future<List<Reminder>> _pendingRemindersOf(String id) async => [
    for (final reminder in await _reminders.getRemindersForEvent(id))
      if (reminder.deliveredAt == null) reminder,
  ]..sort((a, b) => a.triggerAt.compareTo(b.triggerAt));

  DateTime _reminderBase(ScheduleEvent event) => event.allDay
      ? _time.localDate(
          event.startAt.year,
          event.startAt.month,
          event.startAt.day,
          SchedulingService.allDayReminderHour,
          0,
        )
      : event.startAt;

  /// First and last day as stored: midnight UTC, with the end exclusive.
  (DateTime, DateTime) _wholeDays(DateTime first, DateTime last) => (
    DateTime.utc(first.year, first.month, first.day),
    DateTime.utc(last.year, last.month, last.day + 1),
  );

  (DateTime, DateTime) _updatedDays(
    ScheduleEvent event,
    DateTime? first,
    DateTime? last,
  ) {
    final (oldStart, oldEnd) = event.allDay
        ? (event.startAt, event.endAt)
        : _wholeDays(_time.toLocal(event.startAt), _time.toLocal(event.endAt));
    final start = first == null ? oldStart : _wholeDays(first, first).$1;
    // An event that only gets a new first day keeps its length.
    final end = last == null
        ? start.add(oldEnd.difference(oldStart))
        : _wholeDays(last, last).$2;
    return (start, end);
  }

  (DateTime, DateTime) _updatedTimes(
    ScheduleEvent event,
    DateTime? startAt,
    DateTime? endAt,
  ) {
    if (event.allDay) {
      if (startAt == null) {
        throw const SchedulingValidationException(
          'An event that is no longer all-day needs a start time',
        );
      }
      final start = startAt.toUtc();
      return (start, endAt?.toUtc() ?? start.add(const Duration(hours: 1)));
    }
    final start = startAt?.toUtc() ?? event.startAt;
    // An event that only gets a new start keeps its length.
    final end =
        endAt?.toUtc() ?? start.add(event.endAt.difference(event.startAt));
    return (start, end);
  }

  void _requireOrder(DateTime start, DateTime end) {
    if (end.isBefore(start)) {
      throw const SchedulingValidationException(
        'Event end must not be before its start',
      );
    }
  }

  Value<String?> _clearable(String? text) => switch (text) {
    null => const Value.absent(),
    _ when text.trim().isEmpty => const Value(null),
    _ => Value(text),
  };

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
