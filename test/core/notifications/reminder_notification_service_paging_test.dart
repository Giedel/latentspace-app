import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/reminder_dao.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../helpers/test_database.dart';
import 'fake_notification_gateway.dart';

/// Records how many rows the service reads and how it pages.
class _RecordingReminderDao extends ReminderDao {
  _RecordingReminderDao(super.db);

  final List<int?> dueLimits = [];
  int upcomingRows = 0;

  @override
  Future<List<Reminder>> getDueReminders(
    DateTime now, {
    int? limit,
    DateTime? afterTriggerAt,
    String? afterId,
  }) {
    dueLimits.add(limit);
    return super.getDueReminders(
      now,
      limit: limit,
      afterTriggerAt: afterTriggerAt,
      afterId: afterId,
    );
  }

  @override
  Future<List<Reminder>> getUpcomingReminders(
    DateTime from, {
    int? limit,
    DateTime? afterTriggerAt,
    String? afterId,
  }) async {
    final rows = await super.getUpcomingReminders(
      from,
      limit: limit,
      afterTriggerAt: afterTriggerAt,
      afterId: afterId,
    );
    upcomingRows += rows.length;
    return rows;
  }
}

void main() {
  late AppDatabase database;
  late _RecordingReminderDao dao;
  late SchedulingService scheduling;
  late FakeNotificationGateway gateway;
  late ReminderNotificationService notifications;
  late DateTime now;

  setUpAll(tzdata.initializeTimeZones);

  setUp(() {
    database = createTestDatabase();
    dao = _RecordingReminderDao(database);
    now = DateTime.utc(2026, 1, 1, 12);
    scheduling = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    gateway = FakeNotificationGateway();
    notifications = ReminderNotificationService(
      gateway: gateway,
      reminders: dao,
      events: database.scheduleEventDao,
      todos: database.todoItemDao,
      clock: () => now,
      timeZoneSignature: () =>
          const TimeZoneSignature(name: 'UTC', offsetMinutes: 0),
    );
  });

  /// Creates a reminder that was still to come when it was made and is due now.
  Future<void> createDueReminder({
    required String title,
    required DateTime triggerAt,
  }) async {
    final current = now;
    now = triggerAt.subtract(const Duration(days: 1));
    await scheduling.createReminder(title: title, triggerAt: triggerAt);
    now = current;
  }

  tearDown(() async {
    await database.close();
  });

  group('sweepDelivered paging', () {
    test('reads due reminders in bounded pages and retires them all', () async {
      await notifications.initialize();
      for (var minute = 0; minute < 150; minute++) {
        await createDueReminder(
          title: 'Due $minute',
          triggerAt: now.subtract(Duration(minutes: minute + 1)),
        );
      }

      expect(await notifications.sweepDelivered(), 150);

      expect(await database.reminderDao.getPendingReminders(), isEmpty);
      expect(dao.dueLimits, isNotEmpty);
      expect(dao.dueLimits, everyElement(isNotNull));
    });
  });

  group('desired notifications paging', () {
    test('does not reread the same tie group while paging', () async {
      final bounded = ReminderNotificationService(
        gateway: gateway,
        reminders: dao,
        events: database.scheduleEventDao,
        todos: database.todoItemDao,
        clock: () => now,
        timeZoneSignature: () =>
            const TimeZoneSignature(name: 'UTC', offsetMinutes: 0),
        maxScheduled: 2,
      );
      await bounded.initialize();
      // These trigger exactly now, so they are rejected but still fill pages.
      for (var index = 0; index < 20; index++) {
        await createDueReminder(title: 'Expired $index', triggerAt: now);
      }
      await scheduling.createReminder(
        title: 'Valid first',
        triggerAt: now.add(const Duration(hours: 1)),
      );
      await scheduling.createReminder(
        title: 'Valid second',
        triggerAt: now.add(const Duration(hours: 2)),
      );

      await bounded.reconcile();

      expect(gateway.scheduled.values.map((n) => n.title), [
        'Valid first',
        'Valid second',
      ]);
      // Five pages of four rejected rows plus the final page of two rows.
      expect(dao.upcomingRows, 22);
    });
  });
}
