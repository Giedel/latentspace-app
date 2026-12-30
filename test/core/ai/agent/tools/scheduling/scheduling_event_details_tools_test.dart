import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/gateway/action_values.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/list_upcoming_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/read_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/event_details.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../../../../helpers/test_database.dart';
import 'notification_test_support.dart';

/// Colours, whole days and lead-time reminders through the event tools.
void main() {
  late AppDatabase database;
  late SchedulingService service;
  late ReminderNotificationService notifications;
  final now = DateTime(2026, 1, 1, 12);

  setUpAll(tzdata.initializeTimeZones);

  setUp(() {
    database = createTestDatabase();
    service = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    notifications = createTestNotificationService(database, clock: () => now);
  });

  tearDown(() => database.close());

  Future<Map<String, Object?>> run(
    AgentTool tool,
    Map<String, Object?> arguments,
  ) async => (await tool.execute(const ToolContext(), arguments)).toJson();

  Future<Map<String, Object?>> create([Map<String, Object?> more = const {}]) =>
      run(CreateEventTool(service, notifications), {
        'title': 'Trip',
        'start_at': '2026-01-05',
        'end_at': '2026-01-07',
        ...more,
      });

  Future<Map<String, Object?>> update(
    Object? id,
    Map<String, Object?> changes,
  ) => run(UpdateEventTool(service, notifications), {'id': id, ...changes});

  test('dates without times make a whole-day event', () async {
    final result = await create({'color': 'teal'});

    expect(result['all_day'], isTrue);
    expect(result['first_day'], '2026-01-05');
    expect(result['last_day'], '2026-01-07');
    expect(result, isNot(contains('start_at')));
    final event = (await service.getEvent(result['id']! as String))!;
    expect(event.color, EventColor.teal.name);

    final detail = await run(ReadEventTool(service), {'id': result['id']});
    expect(detail['color'], 'teal');
    expect(detail['last_day'], '2026-01-07');
    final listed = await run(ListUpcomingTool(service), {
      'from': '2026-01-04',
      'to': '2026-01-08',
    });
    final item = (listed['items']! as List).single as Map<String, Object?>;
    expect(item['first_day'], '2026-01-05');
    expect(item['last_day'], '2026-01-07');
    expect(
      ActionValues.resultForModel(item, now: now)['day'],
      'Monday',
      reason: 'the model is told the weekday',
    );
  });

  test('an unknown colour is refused', () async {
    await expectLater(
      create({'color': 'neon'}),
      throwsA(isA<ToolValidationException>()),
    );
    expect(await service.listActiveEvents(), isEmpty);
  });

  test('a reminder is set with the event and reported', () async {
    final start = DateTime(2026, 1, 5, 9);
    final result = await create({
      'start_at': '2026-01-05T09:00',
      'end_at': '2026-01-05T10:00',
      'remind_minutes_before': 30,
    });
    final at = start.subtract(const Duration(minutes: 30)).toUtc();
    expect(result['reminder_at'], at.toIso8601String());
    expect((await service.listActiveReminders()).single.triggerAt, at);

    await update(result['id'], {'remind_minutes_before': 60});
    expect(
      (await service.listActiveReminders()).single.triggerAt,
      start.subtract(const Duration(hours: 1)).toUtc(),
    );
  });

  test('a reminder in the past is refused and nothing is saved', () async {
    await expectLater(
      create({
        'start_at': '2026-01-01T12:30',
        'end_at': '2026-01-01T13:00',
        'remind_minutes_before': 60,
      }),
      throwsA(isA<ToolValidationException>()),
    );
    expect(await service.listActiveEvents(), isEmpty);
  });

  test('a time given to a whole-day event makes it timed', () async {
    final id = (await create())['id'];

    final timed = await update(id, {'start_at': '15:00'});

    final event = (await service.getEvent(id! as String))!;
    expect(event.allDay, isFalse);
    expect(event.startAt, DateTime(2026, 1, 5, 15).toUtc());
    expect(timed, isNot(contains('all_day')));
  });

  test('a new date keeps a whole-day event whole', () async {
    final id = (await create())['id'];
    final moved = await update(id, {'start_at': '2026-02-01'});
    expect(moved['first_day'], '2026-02-01');
    expect(moved['last_day'], '2026-02-03');
  });

  test('a colour alone is a change', () async {
    final id = (await create())['id'];
    await update(id, {'color': 'rose'});
    expect((await service.getEvent(id! as String))!.color, 'rose');
    await expectLater(
      update(id, const {}),
      throwsA(isA<ToolValidationException>()),
    );
  });
}
