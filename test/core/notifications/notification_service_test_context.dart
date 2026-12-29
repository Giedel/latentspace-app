import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../helpers/test_database.dart';
import 'fake_notification_gateway.dart';

late AppDatabase database;
late SchedulingService scheduling;
late FakeNotificationGateway gateway;
late ReminderNotificationService notifications;
late DateTime now;

/// The zone name the injected time-zone signature reports.
String zoneName = 'UTC';

/// A reminder trigger that is still in the future for [now].
final DateTime futureTrigger = DateTime.utc(2026, 1, 1, 18);

/// Creates a fresh in-memory database, scheduling service and notification
/// service for one test.
void setUpNotificationService() {
  // SchedulingTime reads tz.local, which needs the zone database.
  tzdata.initializeTimeZones();
  database = createTestDatabase();
  now = DateTime.utc(2026, 1, 1, 12);
  zoneName = 'UTC';
  scheduling = SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
    clock: () => now,
  );
  gateway = FakeNotificationGateway();
  notifications = ReminderNotificationService(
    gateway: gateway,
    reminders: database.reminderDao,
    events: database.scheduleEventDao,
    todos: database.todoItemDao,
    clock: () => now,
    timeZoneSignature: () =>
        TimeZoneSignature(name: zoneName, offsetMinutes: 0),
  );
}

/// Creates a reminder that was still to come when it was made and is due now.
Future<Reminder> createDueReminder({
  required String title,
  required DateTime triggerAt,
}) async {
  final current = now;
  now = triggerAt.subtract(const Duration(days: 1));
  try {
    return await scheduling.createReminder(title: title, triggerAt: triggerAt);
  } finally {
    now = current;
  }
}
