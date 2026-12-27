import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/database/database_providers.dart';
import 'core/notifications/device_time_zone.dart';
import 'core/notifications/flutter_local_notifications_gateway.dart';
import 'core/notifications/reminder_notification_service.dart';
import 'core/services/service_providers.dart';
import 'core/startup/startup_timing.dart';

void main() {
  final startupTiming = StartupTiming();
  startupTiming.mark('app.initialization.begin');
  WidgetsFlutterBinding.ensureInitialized();

  // AppDatabase.open creates a lazy connection; the actual file open and any
  // migration happen on the first query after the startup screen is visible.
  final database = AppDatabase.open();
  final deviceTimeZone = DeviceTimeZone();
  final notificationGateway = FlutterLocalNotificationsGateway();
  final notificationService = ReminderNotificationService(
    gateway: notificationGateway,
    reminders: database.reminderDao,
    events: database.scheduleEventDao,
    todos: database.todoItemDao,
    timeZoneSignature: deviceTimeZone.currentSignature,
    // Runs inside the notification queue on resume, so the zone is applied
    // before the service compares signatures.
    refreshTimeZone: deviceTimeZone.apply,
  );

  startupTiming.mark('runApp.begin');
  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        startupTimingProvider.overrideWithValue(startupTiming),
        deviceTimeZoneProvider.overrideWithValue(deviceTimeZone),
        notificationGatewayProvider.overrideWithValue(notificationGateway),
        reminderNotificationServiceProvider.overrideWithValue(
          notificationService,
        ),
      ],
      child: const LatentSpaceApp(),
    ),
  );

  // Pending notifications are wall-clock based, so they are re-derived when
  // the device time zone or the permission may have changed while the app was
  // in the background. The listener lives as long as the process.
  AppLifecycleListener(
    onResume: () {
      unawaited(
        notificationService.onAppResumed().catchError((Object error) {
          debugPrint('Notification resume failed: $error');
        }),
      );
    },
  );
}
