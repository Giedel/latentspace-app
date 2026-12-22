import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';

import '../../../../notifications/fake_notification_gateway.dart';

/// Notification service over [database] that records on a fake gateway.
ReminderNotificationService createTestNotificationService(
  AppDatabase database, {
  required DateTime Function() clock,
  FakeNotificationGateway? gateway,
}) => ReminderNotificationService(
  gateway: gateway ?? FakeNotificationGateway(),
  reminders: database.reminderDao,
  events: database.scheduleEventDao,
  todos: database.todoItemDao,
  clock: clock,
);
