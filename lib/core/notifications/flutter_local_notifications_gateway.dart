import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'notification_gateway.dart';

/// [NotificationGateway] backed by `flutter_local_notifications`.
///
/// Only Android and iOS are supported by the product. Every other platform
/// reports [NotificationCapability.unsupported], and all operations become
/// no-ops so the planner keeps working with notifications disabled.
///
/// Platform limits:
/// - Android exact alarms need the exact-alarm permission. Availability is
///   re-checked for every schedule and a rejected exact alarm falls back to an
///   inexact one instead of failing. Only an explicit user action may open the
///   permission settings (once per granted session); background reconciles
///   always stay inexact.
/// - iOS keeps only the 64 most recently scheduled pending notifications, so
///   the service above materializes a bounded number of reminders.
class FlutterLocalNotificationsGateway extends NotificationGateway {
  FlutterLocalNotificationsGateway({
    FlutterLocalNotificationsPlugin? plugin,
    TargetPlatform? platform,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _platform = platform ?? defaultTargetPlatform;

  /// Android notification channel used for reminder alerts.
  static const String channelId = 'reminders';
  static const String channelName = 'Reminders';
  static const String channelDescription = 'Alerts for scheduled reminders';

  /// Monochrome small icon (a white bell on transparent) in `drawable`.
  static const String notificationIcon = 'ic_notification';

  /// The Android error code for an exact alarm without permission.
  static const String exactAlarmsErrorCode = 'exact_alarms_not_permitted';

  final FlutterLocalNotificationsPlugin _plugin;
  final TargetPlatform _platform;
  bool _requestedExactAlarms = false;

  bool get _isSupported =>
      _platform == TargetPlatform.android || _platform == TargetPlatform.iOS;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<NotificationCapability> initialize() async {
    if (!_isSupported) {
      return NotificationCapability.unsupported;
    }
    // The plugin schedules through TZDateTime, which needs the zone database.
    // The app applies the device zone to tz.local at startup (DeviceTimeZone);
    // absolute instants keep their instant in any zone.
    if (!tz.timeZoneDatabase.isInitialized) {
      tzdata.initializeTimeZones();
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(notificationIcon),
        iOS: DarwinInitializationSettings(
          // Ask only when a reminder actually needs to be scheduled.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    return const NotificationCapability(supported: true);
  }

  @override
  Future<bool> permissionsGranted() async {
    if (!_isSupported) return false;
    if (_platform == TargetPlatform.android) {
      return await _android?.areNotificationsEnabled() ?? false;
    }
    final options = await _ios?.checkPermissions();
    return options?.isEnabled ?? false;
  }

  @override
  Future<bool> requestPermissions() async {
    if (!_isSupported) return false;
    if (_platform == TargetPlatform.android) {
      return await _android?.requestNotificationsPermission() ?? false;
    }
    return await _ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  @override
  Future<void> schedule(
    ReminderNotification notification, {
    bool requestExactAlarms = false,
  }) async {
    if (!_isSupported) return;
    var exact = await canScheduleExactAlarms();
    if (!exact &&
        requestExactAlarms &&
        _platform == TargetPlatform.android &&
        !_requestedExactAlarms) {
      exact =
          await requestExactAlarmsPermission() ||
          await canScheduleExactAlarms();
      // A dismissed settings screen is asked about again next time; a granted
      // permission is not asked for twice in one session.
      _requestedExactAlarms = exact;
    }
    try {
      await schedulePlatform(notification, exact: exact);
    } on PlatformException catch (error) {
      // The permission can be revoked between the check and the call.
      if (!exact || error.code != exactAlarmsErrorCode) rethrow;
      await schedulePlatform(notification, exact: false);
    }
  }

  @override
  Future<void> cancel(int id) async {
    if (!_isSupported) return;
    await _plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll(Set<int> ids) async {
    if (!_isSupported) return;
    for (final id in ids) {
      await _plugin.cancel(id: id);
    }
  }

  @override
  Future<Set<int>> pendingIds() async {
    if (!_isSupported) return const {};
    final pending = await _plugin.pendingNotificationRequests();
    return {for (final request in pending) request.id};
  }

  /// Whether the platform can schedule exact alarms right now.
  @protected
  Future<bool> canScheduleExactAlarms() async {
    if (_platform != TargetPlatform.android) return true;
    return await _android?.canScheduleExactNotifications() ?? false;
  }

  /// Asks the platform for the exact-alarm permission.
  ///
  /// Android opens the system alarm settings for the app; iOS does not have
  /// such a permission. Returns whether it is granted now.
  @protected
  Future<bool> requestExactAlarmsPermission() async =>
      await _android?.requestExactAlarmsPermission() ?? false;

  /// Schedules [notification], with an exact alarm when [exact] is true.
  @protected
  Future<void> schedulePlatform(
    ReminderNotification notification, {
    required bool exact,
  }) {
    return _plugin.zonedSchedule(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      scheduledDate: tz.TZDateTime.from(
        notification.triggerAt.toUtc(),
        tz.local,
      ),
      notificationDetails: _details,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: notification.reminderId,
    );
  }

  NotificationDetails get _details => const NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );
}
