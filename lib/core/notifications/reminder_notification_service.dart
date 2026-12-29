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

/// Whether a changed reminder will alert.
enum ReminderAlert {
  /// The platform will show a notification at the reminder time.
  scheduled,

  /// The reminder has nothing to announce: it is deleted, delivered or past.
  notNeeded,

  /// Notifications are turned off for the app.
  blocked,

  /// The platform cannot show notifications.
  unavailable,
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
///   adapter falls back to inexact alarms instead of failing. Only an explicit
///   reminder change may ask for the permission, never a background reconcile.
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
    Future<void> Function()? refreshTimeZone,
    this.timeZoneRefreshTimeout = const Duration(seconds: 2),
    this.maxScheduled = defaultMaxScheduled,
  }) : _gateway = gateway, // ignore: prefer_initializing_formals
       _reminders = reminders, // ignore: prefer_initializing_formals
       _events = events, // ignore: prefer_initializing_formals
       _todos = todos, // ignore: prefer_initializing_formals
       _clock = clock ?? DateTime.now,
       _timeZoneSignature =
           timeZoneSignature ?? (() => TimeZoneSignature.of(DateTime.now())),
       _refreshTimeZone = // ignore: prefer_initializing_formals
           refreshTimeZone;

  /// How many reminder notifications are materialized at once.
  static const int defaultMaxScheduled = 50;

  /// How many reminder rows are read at once when paging the due list.
  static const int _duePageSize = 100;

  /// The most notifications kept scheduled at once.
  final int maxScheduled;

  /// How long a time-zone refresh on resume may take.
  final Duration timeZoneRefreshTimeout;

  final NotificationGateway _gateway;
  final ReminderDao _reminders;
  final ScheduleEventDao _events;
  final TodoItemDao _todos;
  final DateTime Function() _clock;
  final TimeZoneSignature Function() _timeZoneSignature;
  final Future<void> Function()? _refreshTimeZone;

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
    // The baseline lets the resume probe detect a permission change even
    // before the first reconcile finished.
    _lastPermissionGranted = await ensurePermissions(request: false);
    return capability;
  }

  /// Initializes again after a failed startup attempt.
  ///
  /// Returns whether the platform is ready. A failure is logged and retried
  /// by the next caller instead of disabling notifications for the session.
  Future<bool> _ensureInitialized() async {
    if (_capability != null) return _isSupported;
    try {
      await _initialize();
    } catch (error, stackTrace) {
      debugPrint(
        'Reminder notification initialization failed: $error\n$stackTrace',
      );
      return false;
    }
    return _isSupported;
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
    // A due reminder whose alarm is still pending is about to fire; the sweep
    // spares it, so the reconcile must not cancel it as stale.
    final keep = await _pendingDueIds();
    // Only a successful reconcile records the signature, so a failed one is
    // retried on the next resume.
    await _gateway.reconcile(desired, reschedule: granted, keep: keep);
    _lastPermissionGranted = granted;
    _lastTimeZone = _timeZoneSignature();
  }

  /// Schedules or cancels the notification of one changed reminder.
  ///
  /// Call after a reminder is created, updated, deleted or completed. Asks for
  /// permission only when there is actually something to schedule.
  ///
  /// [userInitiated] must be true only for a direct user action (the Planner
  /// editing a reminder); model-driven agent tool calls keep the default and
  /// never open a permission prompt. Only a user action may ask for the
  /// notification permission or the exact-alarm permission.
  ///
  /// Returns whether the reminder will alert, so callers never promise an
  /// alert that cannot happen.
  Future<ReminderAlert> handleReminderChanged(
    String reminderId, {
    bool userInitiated = false,
  }) => _serialized(
    () => _handleReminderChanged(reminderId, userInitiated: userInitiated),
  );

  Future<ReminderAlert> _handleReminderChanged(
    String reminderId, {
    required bool userInitiated,
  }) async {
    final notification = await _notificationForId(reminderId);
    if (!_isSupported) {
      return notification == null
          ? ReminderAlert.notNeeded
          : ReminderAlert.unavailable;
    }
    if (notification == null) {
      await _gateway.cancel(notificationIdFor(reminderId));
      return ReminderAlert.notNeeded;
    }
    final granted = await ensurePermissions(request: userInitiated);
    _lastPermissionGranted = granted;
    if (!granted) return ReminderAlert.blocked;
    // Only a direct user action may open the exact-alarm settings; agent
    // tool calls and background reconciles fall back to an inexact alarm.
    await _gateway.schedule(notification, requestExactAlarms: userInitiated);
    return ReminderAlert.scheduled;
  }

  /// Reconciles when the time zone or the permission changed since the last
  /// check, and retries a failed startup initialization.
  ///
  /// Call on app resume. An unchanged state costs at most one permission
  /// probe and no platform scheduling calls. The time-zone refresh runs in
  /// the same serial queue as the reconcile, so a zone flip can never be
  /// recorded as already seen while a reconcile is still using the old zone.
  Future<void> onAppResumed() => _serialized(_onAppResumed);

  Future<void> _onAppResumed() async {
    final retrying = _capability == null;
    if (retrying && !await _ensureInitialized()) return;
    if (!_isSupported) return;
    await _refreshTimeZoneIfNeeded();
    if (retrying) {
      // The startup sweep and reconcile never ran, so do both now.
      await _sweepDelivered();
      await _reconcile();
      return;
    }
    final zoneChanged = _timeZoneSignature() != _lastTimeZone;
    final permissionChanged =
        await ensurePermissions(request: false) != _lastPermissionGranted;
    if (!zoneChanged && !permissionChanged) return;
    await _reconcile();
  }

  /// Applies the device time zone, bounded so a stuck platform channel can
  /// not block the queue.
  Future<void> _refreshTimeZoneIfNeeded() async {
    final refresh = _refreshTimeZone;
    if (refresh == null) return;
    try {
      await refresh().timeout(timeZoneRefreshTimeout);
    } catch (error, stackTrace) {
      debugPrint('Time zone refresh failed: $error\n$stackTrace');
    }
  }

  /// Marks reminders whose trigger has passed as delivered.
  ///
  /// A due reminder is retired unless its alarm is still pending on the
  /// platform, so `getPendingReminders` stops returning reminders that already
  /// fired. Returns how many reminders were retired. Run once at startup.
  Future<int> sweepDelivered() => _serialized(_sweepDelivered);

  /// Marks reminders that alerted while the app was open as delivered.
  ///
  /// Does nothing until the platform is ready: before that it is unknown what
  /// could have alerted, and a missed reminder must not be hidden.
  Future<void> settleDelivered() => _serialized(() async {
    if (_isSupported) await _sweepDelivered();
  });

  Future<int> _sweepDelivered() async {
    // Without notification permission nothing could have been delivered, so
    // a due reminder must stay due for a later sweep. An unsupported platform
    // can never deliver and still retires.
    if (_isSupported && !await ensurePermissions(request: false)) return 0;
    final now = _clock();
    Set<int>? pending;
    var delivered = 0;
    DateTime? afterTriggerAt;
    String? afterId;
    while (true) {
      final page = await _reminders.getDueReminders(
        now,
        limit: _duePageSize,
        afterTriggerAt: afterTriggerAt,
        afterId: afterId,
      );
      if (page.isEmpty) break;
      pending ??= await _gateway.pendingIds();
      for (final reminder in page) {
        if (pending.contains(notificationIdFor(reminder.id))) continue;
        final rows = await _reminders.markDelivered(
          reminder.id,
          deliveredAt: now,
        );
        if (rows == 1) delivered++;
      }
      if (page.length < _duePageSize) break;
      afterTriggerAt = page.last.triggerAt;
      afterId = page.last.id;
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
  /// valid entries were collected or nothing is left. Pages continue after the
  /// `(triggerAt, id)` cursor, so a tie group is never read twice.
  Future<List<ReminderNotification>> _desiredNotifications() async {
    final pageSize = maxScheduled * 2;
    final from = _clock();
    final desired = <ReminderNotification>[];
    DateTime? afterTriggerAt;
    String? afterId;
    while (desired.length < maxScheduled) {
      final page = await _reminders.getUpcomingReminders(
        from,
        limit: pageSize,
        afterTriggerAt: afterTriggerAt,
        afterId: afterId,
      );
      for (final reminder in page) {
        if (desired.length >= maxScheduled) break;
        final notification = await _notificationFor(reminder);
        if (notification != null) desired.add(notification);
      }
      if (page.length < pageSize) break;
      afterTriggerAt = page.last.triggerAt;
      afterId = page.last.id;
    }
    return desired;
  }

  /// Pending platform ids that belong to due, undelivered reminders.
  ///
  /// Those alarms are about to fire and [sweepDelivered] deliberately spares
  /// them, so [reconcile] must keep them even though their trigger instant is
  /// no longer in the desired window.
  Future<Set<int>> _pendingDueIds() async {
    Set<int>? pending;
    final keep = <int>{};
    DateTime? afterTriggerAt;
    String? afterId;
    while (true) {
      final page = await _reminders.getDueReminders(
        _clock(),
        limit: _duePageSize,
        afterTriggerAt: afterTriggerAt,
        afterId: afterId,
      );
      if (page.isEmpty) break;
      pending ??= await _gateway.pendingIds();
      if (pending.isEmpty) return const {};
      for (final reminder in page) {
        final id = notificationIdFor(reminder.id);
        if (pending.contains(id)) keep.add(id);
      }
      if (page.length < _duePageSize) break;
      afterTriggerAt = page.last.triggerAt;
      afterId = page.last.id;
    }
    return keep;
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
