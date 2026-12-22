import 'dart:async';

import 'package:latentspace/core/notifications/notification_gateway.dart';

/// Test double for [NotificationGateway].
///
/// Keeps the platform state in memory so tests can assert on the final
/// scheduled set, not on platform channels. [scheduleError] and
/// [scheduleGate] let a test force a failure or hold a schedule call open.
class FakeNotificationGateway extends NotificationGateway {
  FakeNotificationGateway({
    this.capability = const NotificationCapability(supported: true),
    this.permissionGranted = true,
    this.grantOnRequest = true,
  });

  NotificationCapability capability;
  bool permissionGranted;
  bool grantOnRequest;

  /// Pending notifications by stable id; scheduling an existing id replaces.
  final Map<int, ReminderNotification> scheduled = {};

  /// Ids cancelled so far.
  final List<int> cancelled = [];

  /// Ordered record of the calls the gateway received.
  final List<String> calls = [];

  /// How often the user was asked for permission.
  int permissionRequests = 0;

  /// When set, the next [schedule] call throws it and clears it.
  Object? scheduleError;

  /// When set, the next [schedule] call waits for it and clears it.
  Future<void>? scheduleGate;

  /// Completed when a gated [schedule] call starts waiting.
  Completer<void>? scheduleEntered;

  /// When set, the next [initialize] call throws it and clears it.
  Object? initializeError;

  @override
  Future<NotificationCapability> initialize() async {
    calls.add('initialize');
    final error = initializeError;
    if (error != null) {
      initializeError = null;
      throw error;
    }
    return capability;
  }

  @override
  Future<bool> permissionsGranted() async {
    calls.add('permissionsGranted');
    return permissionGranted;
  }

  @override
  Future<bool> requestPermissions() async {
    calls.add('requestPermissions');
    permissionRequests++;
    permissionGranted = grantOnRequest;
    return permissionGranted;
  }

  /// How often a schedule asked for the exact-alarm permission.
  int exactAlarmRequests = 0;

  @override
  Future<void> schedule(
    ReminderNotification notification, {
    bool requestExactAlarms = false,
  }) async {
    calls.add('schedule:${notification.id}');
    if (requestExactAlarms) exactAlarmRequests++;
    final gate = scheduleGate;
    if (gate != null) {
      scheduleGate = null;
      scheduleEntered?.complete();
      scheduleEntered = null;
      await gate;
    }
    final error = scheduleError;
    if (error != null) {
      scheduleError = null;
      throw error;
    }
    scheduled[notification.id] = notification;
  }

  @override
  Future<void> cancel(int id) async {
    calls.add('cancel:$id');
    cancelled.add(id);
    scheduled.remove(id);
  }

  @override
  Future<void> cancelAll(Set<int> ids) async {
    calls.add('cancelAll:${ids.toList()..sort()}');
    for (final id in ids) {
      await cancel(id);
    }
  }

  /// When set, the next [pendingIds] call throws it and clears it.
  Object? pendingIdsError;

  @override
  Future<Set<int>> pendingIds() async {
    calls.add('pendingIds');
    final error = pendingIdsError;
    if (error != null) {
      pendingIdsError = null;
      throw error;
    }
    return scheduled.keys.toSet();
  }
}
