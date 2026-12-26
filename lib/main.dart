import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/ai/runtime/model_manager/model_runtime_controller.dart';
import 'core/database/app_database.dart';
import 'core/database/database_providers.dart';
import 'core/database/repositories/settings_repository.dart';
import 'core/notifications/device_time_zone.dart';
import 'core/notifications/flutter_local_notifications_gateway.dart';
import 'core/notifications/reminder_notification_service.dart';
import 'core/preferences/app_preferences.dart';
import 'core/services/recovery_service.dart';
import 'core/services/service_providers.dart';
import 'features/settings/controllers/text_scale_controller.dart';
import 'features/settings/controllers/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Open the database once and hand it to Riverpod, then load saved
  // preferences so the first frame already uses the user's theme and text size.
  final database = AppDatabase.open();

  // A task left active by a previous process would block every new task.
  // Recovery is idempotent; a failure must not prevent the app from starting.
  RecoveryResult? startupRecoveryResult;
  try {
    startupRecoveryResult = await RecoveryService(database)
        .recoverInterruptedTasks();
  } catch (error, stackTrace) {
    debugPrint('Startup task recovery failed: $error\n$stackTrace');
  }

  // Wall-clock scheduling converts through tz.local, so the device zone must
  // be applied before the first provider reads it. The platform lookup is
  // bounded: a stuck channel can delay startup by seconds at most, and a
  // failure keeps the previous zone (UTC by default).
  final deviceTimeZone = DeviceTimeZone();
  try {
    await deviceTimeZone.apply().timeout(const Duration(seconds: 2));
  } catch (error, stackTrace) {
    debugPrint('Startup time zone detection failed: $error\n$stackTrace');
  }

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

  final preferences = await AppPreferences.load(
    SettingsRepository(database.settingsDao),
  );

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        startupRecoveryResultProvider.overrideWithValue(startupRecoveryResult),
        notificationGatewayProvider.overrideWithValue(notificationGateway),
        reminderNotificationServiceProvider.overrideWithValue(
          notificationService,
        ),
        themeModeControllerProvider.overrideWith(
          () => ThemeController(initial: preferences.themeMode),
        ),
        textScaleControllerProvider.overrideWith(
          () => TextScaleController(initial: preferences.textScale),
        ),
      ],
      child: const _ModelRuntimeStartup(child: LatentSpaceApp()),
    ),
  );

  // Pending notifications are wall-clock based, so they are re-derived when
  // the device time zone or the permission may have changed while the app was
  // in the background. The listener lives as long as the process.
  AppLifecycleListener(
    onResume: () => _runNotificationTask(notificationService.onAppResumed),
  );

  // Notification setup runs after the first frame is requested, so a slow or
  // missing platform channel can never block startup. Retiring already-fired
  // reminders before reconciling keeps getPendingReminders accurate.
  _runNotificationTask(() async {
    await notificationService.initialize();
    await notificationService.sweepDelivered();
    await notificationService.reconcile();
  });
}

/// Runs [task] in the background without letting its failure crash the app.
void _runNotificationTask(Future<void> Function() task) {
  unawaited(
    task().catchError((Object error, StackTrace stackTrace) {
      debugPrint('Notification task failed: $error\n$stackTrace');
    }),
  );
}

class _ModelRuntimeStartup extends ConsumerStatefulWidget {
  const _ModelRuntimeStartup({required this.child});

  final Widget child;

  @override
  ConsumerState<_ModelRuntimeStartup> createState() =>
      _ModelRuntimeStartupState();
}

class _ModelRuntimeStartupState extends ConsumerState<_ModelRuntimeStartup> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(modelRuntimeControllerProvider.notifier).initialize(),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
