import 'package:flutter/foundation.dart';

import '../database/app_database.dart';
import '../database/daos/reminder_dao.dart';
import '../database/daos/schedule_event_dao.dart';
import '../database/daos/todo_item_dao.dart';
import 'notification_gateway.dart';
import 'notification_ids.dart';

/// A snapshot of the device time zone at one instant.
///
/// The scheduling tables store UTC instants, but wall-clock based behavior
/// (and the platform's own alarm bookkeeping) can shift when the user travels
/// or a daylight-saving rule changes. Comparing this signature on app resume
/// tells the service when pending notifications must be re-derived.
@immutable
class TimeZoneSignature {
  const TimeZoneSignature({required this.name, required this.offsetMinutes});

  /// The signature of the zone that [instant] is displayed in.
  factory TimeZoneSignature.of(DateTime instant) => TimeZoneSignature(
    name: instant.timeZoneName,
    offsetMinutes: instant.timeZoneOffset.inMinutes,
  );

  /// The zone identifier, for example `Europe/Berlin` or `CET`.
  final String name;

  /// The UTC offset of the zone at that instant, in minutes.
  final int offsetMinutes;

  @override
  bool operator ==(Object other) =>
      other is TimeZoneSignature &&
      other.name == name &&
      other.offsetMinutes == offsetMinutes;

  @override
  int get hashCode => Object.hash(name, offsetMinutes);

  @override
  String toString() => '$name (${offsetMinutes >= 0 ? '+' : ''}$offsetMinutes)';
}

/// Keeps platform reminder notifications in sync with the scheduling tables.
///
/// Only reminders notify: events and todos are silent unless a reminder links
/// to them. The service derives the desired notifications from the reminder
/// DAO, so it never materializes an unbounded list: at most [maxScheduled]
/// nearest reminders are scheduled.
///
/// Platform limits are documented here and handled by the adapter:
/// - iOS keeps only the 64 most recently scheduled pending notifications per
///   app, so the default limit is 50 with headroom.
/// - Android exact alarms need the exact-alarm permission; without it the
///   adapter falls back to inexact alarms instead of failing.
/// - Time-zone changes are noticed when the app resumes (by comparing
///   [TimeZoneSignature] values) because no platform channel reports them
///   while the app runs.
///
/// Every operation that touches the platform runs through one serial queue, so
/// a reconcile that is already in flight can never re-schedule a stale trigger
/// after a later change was handled.
class ReminderNotificationService {
  ReminderNotificationService({
    required NotificationGateway gateway,
    required ReminderDao reminders,
    required ScheduleEventDao events,
    required TodoItemDao todos,
    DateTime Function()? clock,
    TimeZoneSignature Function()? timeZoneSignature,
    this.maxScheduled = defaultMaxScheduled,
  }) : _gateway = gateway, // ignore: prefer_initializing_formals
       _reminders = reminders, // ignore: prefer_initializing_formals
       _events = events, // ignore: prefer_initializing_formals
       _todos = todos, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now,
       _timeZoneSignature =
           timeZoneSignature ?? (() => TimeZoneSignature.of(DateTime.now()));

  /// How many reminder notifications are materialized at once.
  static const int defaultMaxScheduled = 50;

  /// The most notifications kept scheduled at once.
  final int maxScheduled;

  final NotificationGateway _gateway;
  final ReminderDao _reminders;
  final ScheduleEventDao _events;
  final TodoItemDao _todos;
  final DateTime Function() _clock;
  final TimeZoneSignature Function() _timeZoneSignature;

  NotificationCapability? _capability;
  TimeZoneSignature? _lastTimeZone;
  bool? _lastPermissionGranted;
  Future<void> _queue = Future<void>.value();

  bool get _isSupported => _capability?.supported ?? false;

  /// The stable platform notification id of [reminderId].
  ///
  /// One reminder row is one occurrence in the current schema, so the id only
  /// depends on the reminder. A future recurring reminder that materializes
  /// several occurrences must include the occurrence in the key.
  static int notificationIdFor(String reminderId) =>
      stableNotificationId('reminder:$reminderId');

  /// Prepares the platform gateway and records the current time zone.
  ///
  /// Returns the platform capability. Safe to call once per app start.
  Future<NotificationCapability> initialize() => _serialized(_initialize);

  Future<NotificationCapability> _initialize() async {
    final capability = await _gateway.initialize();
    _capability = capability;
    _lastTimeZone = _timeZoneSignature();
    return capability;
  }

  /// Makes the platform notifications match the scheduling tables.
  ///
  /// Run on startup and after a time-zone or permission change. Never prompts
  /// for permission: without it no notification is scheduled, but stale
  /// pending ones are still cancelled.
  Future<void> reconcile() => _serialized(_reconcile);

  Future<void> _reconcile() async {
    if (!_isSupported) return;
    final desired = await _desiredNotifications();
    final granted = await ensurePermissions(request: false);
    // Only a successful reconcile records the signature, so a failed one is
    // retried on the next resume.
    await _gateway.reconcile(desired, reschedule: granted);
    _lastPermissionGranted = granted;
    _lastTimeZone = _timeZoneSignature();
  }

  /// Schedules or cancels the notification of one changed reminder.
  ///
  /// Call after a reminder is created, updated, deleted or completed. Asks for
  /// permission only when there is actually something to schedule.
  Future<void> handleReminderChanged(String reminderId) =>
      _serialized(() => _handleReminderChanged(reminderId));

  /// Handles several changed reminders, for example the linked reminders of a
  /// completed or deleted parent.
  Future<void> handleRemindersChanged(Iterable<String> reminderIds) =>
      _serialized(() async {
        for (final reminderId in reminderIds) {
          await _handleReminderChanged(reminderId);
        }
      });

  Future<void> _handleReminderChanged(String reminderId) async {
    if (!_isSupported) return;
    final notification = await _notificationForId(reminderId);
    if (notification == null) {
      await _gateway.cancel(notificationIdFor(reminderId));
      return;
    }
    final granted = await ensurePermissions();
    _lastPermissionGranted = granted;
    if (!granted) return;
    await _gateway.schedule(notification);
  }

  /// Reconciles when the time zone or the permission changed since the last
  /// check.
  ///
  /// Call on app resume. An unchanged state costs at most one permission
  /// probe and no platform scheduling calls.
  Future<void> onAppResumed() => _serialized(_onAppResumed);

  Future<void> _onAppResumed() async {
    if (!_isSupported || _lastTimeZone == null) return;
    final zoneChanged = _timeZoneSignature() != _lastTimeZone;
    final permissionChanged =
        _lastPermissionGranted != null &&
        await ensurePermissions(request: false) != _lastPermissionGranted;
    if (!zoneChanged && !permissionChanged) return;
    await _reconcile();
  }

  /// Marks reminders whose trigger has passed as delivered.
  ///
  /// A due reminder is retired unless its alarm is still pending on the
  /// platform, so `getPendingReminders` stops returning reminders that already
  /// fired. Returns how many reminders were retired. Run once at startup.
  Future<int> sweepDelivered() => _serialized(_sweepDelivered);

  Future<int> _sweepDelivered() async {
    final now = _clock();
    final due = await _reminders.getDueReminders(now);
    if (due.isEmpty) return 0;
    final pending = await _gateway.pendingIds();
    var delivered = 0;
    for (final reminder in due) {
      if (pending.contains(notificationIdFor(reminder.id))) continue;
      final rows = await _reminders.markDelivered(
        reminder.id,
        deliveredAt: now,
      );
      if (rows == 1) delivered++;
    }
    return delivered;
  }

  /// Returns whether notification permission is granted, asking the user
  /// first when [request] is true and it is not granted yet.
  Future<bool> ensurePermissions({bool request = true}) async {
    if (!_isSupported) return false;
    if (await _gateway.permissionsGranted()) return true;
    return request ? _gateway.requestPermissions() : false;
  }

  /// The nearest reminders worth notifying, up to [maxScheduled].
  ///
  /// Reminders that must not notify (expired, deleted, delivered, or linked to
  /// a missing parent) do not consume the limit: the DAO is paged until enough
  /// valid entries were collected or nothing is left. Each page starts at the
  /// last trigger instant seen, so no reminder is skipped.
  Future<List<ReminderNotification>> _desiredNotifications() async {
    final pageSize = maxScheduled * 2;
    final desired = <ReminderNotification>[];
    final seen = <String>{};
    var cursor = _clock();
    while (desired.length < maxScheduled) {
      // The rows before the cursor are all seen already, so asking for one
      // extra page plus the seen count returns a fresh page after them.
      final limit = pageSize + seen.length;
      final page = await _reminders.getUpcomingReminders(cursor, limit: limit);
      for (final reminder in page) {
        if (desired.length >= maxScheduled) break;
        if (!seen.add(reminder.id)) continue;
        final notification = await _notificationFor(reminder);
        if (notification != null) desired.add(notification);
      }
      if (page.length < limit) break;
      cursor = page.last.triggerAt;
    }
    return desired;
  }

  Future<ReminderNotification?> _notificationForId(String reminderId) async {
    final reminder = await _reminders.findById(reminderId);
    if (reminder == null) return null;
    return _notificationFor(reminder);
  }

  /// The notification for [reminder], or null when it must not notify.
  Future<ReminderNotification?> _notificationFor(Reminder reminder) async {
    if (reminder.deletedAt != null || reminder.deliveredAt != null) {
      return null;
    }
    final triggerAt = reminder.triggerAt.toUtc();
    if (!triggerAt.isAfter(_clock())) return null;
    final parentTitle = await _parentTitle(reminder);
    if ((reminder.eventId != null || reminder.todoId != null) &&
        parentTitle == null) {
      return null;
    }
    return ReminderNotification(
      id: notificationIdFor(reminder.id),
      reminderId: reminder.id,
      title: reminder.title ?? parentTitle ?? 'Reminder',
      triggerAt: triggerAt,
    );
  }

  /// The active parent's title, or null when the parent is missing/deleted.
  Future<String?> _parentTitle(Reminder reminder) async {
    final eventId = reminder.eventId;
    if (eventId != null) {
      final event = await _events.findById(eventId);
      return event == null || event.deletedAt != null ? null : event.title;
    }
    final todoId = reminder.todoId;
    if (todoId != null) {
      final todo = await _todos.findById(todoId);
      return todo == null || todo.deletedAt != null ? null : todo.title;
    }
    return null;
  }

  /// Runs [action] after every previously queued action finished.
  ///
  /// A failed action does not poison the queue: the next one still runs.
  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
