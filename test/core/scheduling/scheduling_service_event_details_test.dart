import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/event_details.dart';
import 'package:latentspace/core/scheduling/scheduling_errors.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/scheduling/scheduling_time.dart';
import 'package:latentspace/core/scheduling/upcoming_agenda.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../helpers/test_database.dart';

/// Colours, whole days and lead-time reminders of events.
/// [instant] as a plain UTC time, which is what the agenda gives.
DateTime plainUtc(DateTime instant) => DateTime.fromMicrosecondsSinceEpoch(
  instant.microsecondsSinceEpoch,
  isUtc: true,
);

void main() {
  late AppDatabase database;
  final now = DateTime.utc(2026, 3, 1, 12);

  setUpAll(tzdata.initializeTimeZones);
  setUp(() => database = createTestDatabase());
  tearDown(() => database.close());

  SchedulingService serviceIn(String zone) => SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
    time: SchedulingTime(zone: tz.getLocation(zone)),
    clock: () => now,
  );

  Future<ScheduleEvent> trip(
    SchedulingService service, {
    int first = 10,
    int last = 12,
    String? repeat,
    Duration? lead,
  }) => service.createEvent(
    title: 'Trip',
    startAt: DateTime(2026, 3, first, 15, 30),
    endAt: DateTime(2026, 3, last),
    allDay: true,
    recurrenceRule: repeat,
    reminderLead: lead,
  );

  Future<List<Reminder>> remindersOf(ScheduleEvent event) =>
      database.reminderDao.getRemindersForEvent(event.id);

  group('whole days', () {
    test('are stored as dates and include the last day', () async {
      final event = await trip(serviceIn('Asia/Manila'));

      expect(event.allDay, isTrue);
      expect(event.startAt, DateTime.utc(2026, 3, 10));
      expect(event.endAt, DateTime.utc(2026, 3, 13));
      expect(event.firstDay, DateTime.utc(2026, 3, 10));
      expect(event.lastDay, DateTime.utc(2026, 3, 12));
    });

    test('stay on their dates in another time zone', () async {
      await trip(serviceIn('Asia/Manila'));
      for (final zone in [
        'Asia/Manila',
        'America/Los_Angeles',
        'Pacific/Kiritimati',
        'Pacific/Pago_Pago',
      ]) {
        final location = tz.getLocation(zone);
        Future<List<UpcomingItem>> on(int day) => serviceIn(zone).getUpcoming(
          from: tz.TZDateTime(location, 2026, 3, day),
          to: tz.TZDateTime(location, 2026, 3, day + 1),
        );
        expect(await on(9), isEmpty, reason: zone);
        expect(await on(13), isEmpty, reason: zone);
        for (final day in [10, 11, 12]) {
          final item = (await on(day)).single;
          expect(item.allDay, isTrue);
          expect(item.firstDay, DateTime.utc(2026, 3, 10), reason: zone);
          expect(item.lastDay, DateTime.utc(2026, 3, 12), reason: zone);
          expect(item.at, plainUtc(tz.TZDateTime(location, 2026, 3, 10)));
          expect(item.endAt, plainUtc(tz.TZDateTime(location, 2026, 3, 13)));
        }
      }
    });

    test('repeat on whole days across a clock change', () async {
      // New York moves its clocks on March 8.
      final service = serviceIn('America/New_York');
      await trip(service, first: 7, last: 8, repeat: 'FREQ=WEEKLY;COUNT=2');
      final location = tz.getLocation('America/New_York');

      final items = await service.getUpcoming(
        from: tz.TZDateTime(location, 2026, 3, 8, 23),
        to: tz.TZDateTime(location, 2026, 3, 31),
      );

      expect(
        [for (final item in items) (item.firstDay!.day, item.lastDay!.day)],
        [(7, 8), (14, 15)],
      );
      expect(items.every((item) => item.isRecurring), isTrue);
      expect(items.last.at, plainUtc(tz.TZDateTime(location, 2026, 3, 14)));
    });

    test('refuse a last day before the first', () async {
      await expectLater(
        trip(serviceIn('Etc/UTC'), first: 12, last: 10),
        throwsA(isA<SchedulingValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('keep their length when only the first day changes', () async {
      final service = serviceIn('Etc/UTC');
      final event = await trip(service);
      final moved = await service.updateEvent(
        event.id,
        startAt: DateTime(2026, 4, 1),
      );
      expect(moved.firstDay, DateTime.utc(2026, 4, 1));
      expect(moved.lastDay, DateTime.utc(2026, 4, 3));
    });

    test('can become timed, and timed events can become whole days', () async {
      final service = serviceIn('Asia/Manila');
      final event = await trip(service);

      await expectLater(
        service.updateEvent(event.id, allDay: false),
        throwsA(isA<SchedulingValidationException>()),
      );
      final start = DateTime.utc(2026, 3, 10, 20);
      final timed = await service.updateEvent(
        event.id,
        allDay: false,
        startAt: start,
      );
      expect(timed.allDay, isFalse);
      expect(timed.startAt, start);
      expect(timed.endAt, start.add(const Duration(hours: 1)));

      final whole = await service.updateEvent(event.id, allDay: true);
      // 20:00 UTC is already March 11 in Manila.
      expect(whole.firstDay, DateTime.utc(2026, 3, 11));
      expect(whole.lastDay, DateTime.utc(2026, 3, 11));
    });
  });

  test('a colour and a place reach the agenda, and a place can go', () async {
    final service = serviceIn('Etc/UTC');
    final start = now.add(const Duration(days: 1));
    final event = await service.createEvent(
      title: 'Lunch',
      location: 'Harbour',
      startAt: start,
      endAt: start.add(const Duration(hours: 1)),
      color: EventColor.teal,
    );
    final item = (await service.getUpcoming()).single;
    expect(item.color, EventColor.teal);
    expect(item.location, 'Harbour');
    expect(item.allDay, isFalse);
    expect(item.isRecurring, isFalse);

    final updated = await service.updateEvent(
      event.id,
      location: '',
      color: EventColor.rose,
    );
    expect(updated.location, isNull);
    expect(updated.color, 'rose');
    expect(updated.startAt, start);
  });

  group('a lead-time reminder', () {
    late SchedulingService service;
    final start = now.add(const Duration(days: 2));

    setUp(() => service = serviceIn('Asia/Manila'));

    Future<ScheduleEvent> meeting({Duration? lead}) => service.createEvent(
      title: 'Meeting',
      startAt: start,
      endAt: start.add(const Duration(hours: 1)),
      reminderLead: lead,
    );

    test('is added with the event', () async {
      const lead = Duration(minutes: 10);
      final event = await meeting(lead: lead);
      final reminder = (await remindersOf(event)).single;
      expect(reminder.triggerAt, start.subtract(lead));
      expect(await service.eventReminderLead(event.id), lead);
    });

    test('of whole days counts from the morning of the first', () async {
      final event = await trip(service, lead: const Duration(days: 1));
      expect(
        (await remindersOf(event)).single.triggerAt,
        DateTime.utc(2026, 3, 9, 1),
      );
    });

    test('that has passed adds neither the event nor the reminder', () async {
      await expectLater(
        meeting(lead: const Duration(days: 3)),
        throwsA(isA<PastReminderException>()),
      );
      expect(await service.listActiveEvents(), isEmpty);
      expect(await service.listActiveReminders(), isEmpty);
    });

    test('must not be negative or too early', () async {
      for (final lead in const [Duration(minutes: -1), Duration(days: 29)]) {
        await expectLater(
          meeting(lead: lead),
          throwsA(isA<SchedulingValidationException>()),
        );
      }
    });

    test('moves with the event, but not one that already alerted', () async {
      final event = await meeting(lead: const Duration(hours: 1));
      final delivered = await service.createReminder(
        triggerAt: now.add(const Duration(minutes: 1)),
        eventId: event.id,
      );
      await database.reminderDao.markDelivered(delivered.id, deliveredAt: now);

      await service.updateEvent(
        event.id,
        startAt: start.add(const Duration(days: 1)),
      );

      expect(
        await service.eventReminderLead(event.id),
        const Duration(hours: 1),
      );
      final kept = await service.getReminder(delivered.id);
      expect(kept!.triggerAt, delivered.triggerAt);
    });

    test('stays where it is when only the title changes', () async {
      final event = await meeting(lead: const Duration(hours: 1));
      final before = (await remindersOf(event)).single;
      await service.updateEvent(event.id, title: 'Review');
      expect((await remindersOf(event)).single, before);
    });

    test('can be changed and taken away', () async {
      final event = await meeting(lead: const Duration(hours: 1));
      await service.setEventReminder(event.id, Duration.zero);
      expect((await remindersOf(event)).single.triggerAt, start);
      await service.setEventReminder(event.id, null);
      expect(await remindersOf(event), isEmpty);
      expect(await service.eventReminderLead(event.id), isNull);
    });

    test('keeps the old one when the new one has passed', () async {
      final event = await meeting(lead: const Duration(hours: 1));
      await expectLater(
        service.setEventReminder(event.id, const Duration(days: 3)),
        throwsA(isA<PastReminderException>()),
      );
      expect(
        await service.eventReminderLead(event.id),
        const Duration(hours: 1),
      );
    });
  });
}
