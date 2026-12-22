import 'package:flutter/foundation.dart';

/// One reminder occurrence that should produce a local notification.
///
/// [id] is the stable platform notification id ([stableNotificationId] over
/// the occurrence key). Scheduling the same [id] again replaces the previous
/// notification, which is what prevents duplicates.
@immutable
class ReminderNotification {
  const ReminderNotification({
    required this.id,
    required this.reminderId,
    required this.title,
    required this.triggerAt,
    this.body,
  });

  /// Stable platform notification id.
  final int id;

  /// The reminder row this notification belongs to.
  final String reminderId;

  /// The notification title.
  final String title;

  /// Optional notification body.
  final String? body;

  /// The trigger instant, in UTC.
  final DateTime triggerAt;

  @override
  bool operator ==(Object other) =>
      other is ReminderNotification &&
      other.id == id &&
      other.reminderId == reminderId &&
      other.title == title &&
      other.body == body &&
      other.triggerAt == triggerAt;

  @override
  int get hashCode => Object.hash(id, reminderId, title, body, triggerAt);

  @override
  String toString() =>
      'ReminderNotification(id: $id, reminderId: $reminderId, '
      'title: $title, triggerAt: $triggerAt)';
}

/// What the platform notification stack can do on this device.
@immutable
class NotificationCapability {
  const NotificationCapability({
    required this.supported,
    required this.exactAlarms,
  });

  /// The platform can show local notifications (Android and iOS only).
  final bool supported;

  /// The platform can schedule exact alarms right now. When false, callers
  /// still schedule, but the system may delay delivery.
  final bool exactAlarms;

  /// No local notification support on this platform.
  static const NotificationCapability unsupported = NotificationCapability(
    supported: false,
    exactAlarms: false,
  );
}

/// The platform boundary for local notifications.
///
/// Implementations wrap a platform plugin; tests use a fake. [reconcile] is
/// implemented here on top of the primitives so every gateway gets the same
/// duplicate-free behavior.
abstract class NotificationGateway {
  /// Prepares the platform plugin and reports its capability.
  Future<NotificationCapability> initialize();

  /// Whether the user has granted notification permission.
  Future<bool> permissionsGranted();

  /// Asks the user for notification permission. Returns the result.
  Future<bool> requestPermissions();

  /// Schedules [notification], replacing any pending notification with the
  /// same id.
  Future<void> schedule(ReminderNotification notification);

  /// Cancels the pending notification with [id], if any.
  Future<void> cancel(int id);

  /// Cancels every pending notification in [ids].
  Future<void> cancelAll(Set<int> ids);

  /// The ids currently scheduled on the platform.
  Future<Set<int>> pendingIds();

  /// Makes the platform state match [desired].
  ///
  /// Pending ids that are no longer desired are cancelled, then, unless
  /// [reschedule] is false, every desired notification is (re)scheduled.
  /// Repeating a stable id replaces it, so no duplicate can appear.
  /// Rescheduling all desired entries also refreshes a changed title or
  /// trigger for an unchanged id. Callers pass [reschedule] false when the
  /// platform cannot show notifications (permission missing) but stale ones
  /// still have to be cancelled.
  Future<void> reconcile(
    Iterable<ReminderNotification> desired, {
    bool reschedule = true,
  }) async {
    final desiredById = {
      for (final notification in desired) notification.id: notification,
    };
    final pending = await pendingIds();
    final stale = pending.difference(desiredById.keys.toSet());
    if (stale.isNotEmpty) {
      await cancelAll(stale);
    }
    if (!reschedule) return;
    for (final notification in desiredById.values) {
      await schedule(notification);
    }
  }
}
