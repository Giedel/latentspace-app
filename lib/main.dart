import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/database/database_providers.dart';
import 'core/database/repositories/settings_repository.dart';
import 'core/notifications/flutter_local_notifications_gateway.dart';
import 'core/notifications/reminder_notification_service.dart';
import 'core/preferences/app_preferences.dart';
import 'core/services/recovery_service.dart';
import 'features/settings/controllers/text_scale_controller.dart';
import 'features/settings/controllers/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Open the database once and hand it to Riverpod, then load saved
  // preferences so the first frame already uses the user's theme and text size.
  final database = AppDatabase.open();

  // A task left active by a previous process would block every new task.
  // Recovery is idempotent; a failure must not prevent the app from starting.
  try {
    await RecoveryService(database).recoverInterruptedTasks();
  } catch (error, stackTrace) {
    debugPrint('Startup task recovery failed: $error\n$stackTrace');
  }

  // Local reminder notifications. Initialization and reconciliation must
  // never keep the app from starting, and unsupported platforms no-op.
  final notificationService = ReminderNotificationService(
    gateway: FlutterLocalNotificationsGateway(),
    reminders: database.reminderDao,
    events: database.scheduleEventDao,
    todos: database.todoItemDao,
  );
  try {
    await notificationService.initialize();
    _runNotificationTask(notificationService.reconcile);
  } catch (error, stackTrace) {
    debugPrint('Startup notification setup failed: $error\n$stackTrace');
  }
  // Pending notifications are wall-clock based, so they are re-derived when
  // the device time zone may have changed while the app was in the background.
  AppLifecycleListener(
    onResume: () => _runNotificationTask(notificationService.onAppResumed),
  );

  final preferences = await AppPreferences.load(
    SettingsRepository(database.settingsDao),
  );

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        themeModeControllerProvider.overrideWith(
          () => ThemeController(initial: preferences.themeMode),
        ),
        textScaleControllerProvider.overrideWith(
          () => TextScaleController(initial: preferences.textScale),
        ),
      ],
      child: const LatentSpaceApp(),
    ),
  );
}

/// Runs [task] in the background without letting its failure crash the app.
void _runNotificationTask(Future<void> Function() task) {
  unawaited(
    task().catchError((Object error, StackTrace stackTrace) {
      debugPrint('Notification task failed: $error\n$stackTrace');
    }),
  );
}
