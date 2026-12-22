import 'package:flutter/foundation.dart';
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
/// - Android exact alarms need the exact-alarm permission. When it is not
///   granted the adapter schedules inexact alarms instead of failing.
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

  /// The launcher icon is the only icon asset guaranteed to exist.
  static const String _icon = '@mipmap/ic_launcher';

  final FlutterLocalNotificationsPlugin _plugin;
  final TargetPlatform _platform;
  NotificationCapability _capability = NotificationCapability.unsupported;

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
      return _capability = NotificationCapability.unsupported;
    }
    // The plugin schedules through TZDateTime, which needs the zone database.
    // tz.local stays UTC unless the app sets it; absolute instants scheduled
    // through TZDateTime.from keep their instant in any zone.
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_icon),
        iOS: DarwinInitializationSettings(
          // Ask only when a reminder actually needs to be scheduled.
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    final exactAlarms = _platform == TargetPlatform.android
        ? await _android?.canScheduleExactNotifications() ?? false
        : true;
    return _capability = NotificationCapability(
      supported: true,
      exactAlarms: exactAlarms,
    );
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
  Future<void> schedule(ReminderNotification notification) async {
    if (!_isSupported) return;
    await _plugin.zonedSchedule(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      scheduledDate: tz.TZDateTime.from(
        notification.triggerAt.toUtc(),
        tz.local,
      ),
      notificationDetails: _details,
      androidScheduleMode: _capability.exactAlarms
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: notification.reminderId,
    );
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
