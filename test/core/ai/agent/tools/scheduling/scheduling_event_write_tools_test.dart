import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/notifications/reminder_notification_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../../../../helpers/test_database.dart';
import 'notification_test_support.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  late ReminderNotificationService notifications;
  late DateTime now;

  setUpAll(() {
    tzdata.initializeTimeZones();
  });

  setUp(() {
    database = createTestDatabase();
    now = DateTime.utc(2026, 1, 1, 12);
    service = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    notifications = createTestNotificationService(database, clock: () => now);
  });

  tearDown(() async {
    await database.close();
  });

  ToolExecutor executorWith(AgentTool tool) =>
      ToolExecutor(registry: ToolRegistry()..register(tool));

  group('create_event', () {
    test('creates an event and returns a bounded summary', () async {
      final result = await CreateEventTool(service, notifications).execute(
        const ToolContext(),
        {
          'title': '  Standup  ',
          'description': 'Daily sync',
          'start_at': now.toIso8601String(),
          'end_at': now.add(const Duration(minutes: 30)).toIso8601String(),
        },
      );
      final output = result.toJson();

      expect(output['id'], isA<String>());
      expect(output['title'], 'Standup');
      expect(output['created'], isTrue);
      expect(output.containsKey('description'), isFalse);
      final stored = await service.getEvent(output['id']! as String);
      expect(stored, isNotNull);
      expect(stored!.title, 'Standup');
      expect(stored.description, 'Daily sync');
      expect(stored.startAt.isUtc, isTrue);
    });

    test('rejects dates that do not exist instead of moving them', () async {
      Future<ToolResult> create(String start, String end) =>
          CreateEventTool(service, notifications).execute(const ToolContext(), {
            'title': 'Trip',
            'start_at': start,
            'end_at': end,
          });
      for (final start in ['2026-02-30T09:00', '20260230T0900', '2026-13-01']) {
        await expectLater(
          create(start, '2026-12-31T10:00'),
          throwsA(isA<ToolValidationException>()),
          reason: start,
        );
      }
      expect(await database.select(database.scheduleEvents).get(), isEmpty);
      await create('2028-02-29T09:00', '2028-02-29T10:00');
    });

    test('stores instants in UTC', () async {
      final local = DateTime(2026, 3, 1, 9);
      final result = await CreateEventTool(service, notifications).execute(
        const ToolContext(),
        {
          'title': 'Local',
          'start_at': local.toIso8601String(),
          'end_at': local.add(const Duration(hours: 1)).toIso8601String(),
        },
      );
      final stored = await service.getEvent(result.toJson()['id']! as String);

      expect(stored!.startAt, local.toUtc());
      expect(stored.startAt.isUtc, isTrue);
    });

    test('rejects an end before the start without writing', () async {
      await expectLater(
        CreateEventTool(service, notifications).execute(const ToolContext(), {
          'title': 'Backwards',
          'start_at': now.toIso8601String(),
          'end_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
        }),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('rejects an unsupported recurrence rule', () async {
      await expectLater(
        CreateEventTool(service, notifications).execute(const ToolContext(), {
          'title': 'Recurring',
          'start_at': now.toIso8601String(),
          'end_at': now.add(const Duration(hours: 1)).toIso8601String(),
          'recurrence_rule': 'FREQ=YEARLY',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });

    test('rejects malformed instants', () async {
      await expectLater(
        CreateEventTool(service, notifications).execute(const ToolContext(), {
          'title': 'Bad',
          'start_at': 'tomorrow',
          'end_at': now.toIso8601String(),
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('requires a user permission decision for the write', () async {
      final tool = CreateEventTool(service, notifications);
      final executor = executorWith(tool);
      final arguments = {
        'title': 'Guarded',
        'start_at': now.toIso8601String(),
        'end_at': now.add(const Duration(hours: 1)).toIso8601String(),
      };

      await expectLater(
        executor.execute(
          toolName: tool.name,
          arguments: arguments,
          context: const ToolContext(),
        ),
        throwsA(isA<ToolPermissionException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);

      final result = await executor.execute(
        toolName: tool.name,
        arguments: arguments,
        context: const ToolContext(),
        approvalState: ApprovalState.approved,
      );
      expect(result.toJson()['created'], isTrue);
      expect(await database.scheduleEventDao.getActiveEvents(), hasLength(1));
    });

    test('does not write after cancellation', () async {
      final token = ToolCancellation()..cancel();

      await expectLater(
        CreateEventTool(service, notifications).execute(
          ToolContext(cancellation: token),
          {
            'title': 'Cancelled',
            'start_at': now.toIso8601String(),
            'end_at': now.add(const Duration(hours: 1)).toIso8601String(),
          },
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(await database.scheduleEventDao.getActiveEvents(), isEmpty);
    });
  });

  group('update_event', () {
    late ScheduleEvent event;

    setUp(() async {
      event = await service.createEvent(
        title: 'Old',
        description: 'Old description',
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );
    });

    test('updates supplied fields only', () async {
      final result = await UpdateEventTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': event.id, 'title': '  New  '});
      final output = result.toJson();

      expect(output['title'], 'New');
      expect(output['updated'], isTrue);
      final stored = await service.getEvent(event.id);
      expect(stored!.title, 'New');
      expect(stored.description, 'Old description');
      expect(stored.startAt, event.startAt);
    });

    test('a new start with the old end keeps the length', () async {
      final start = event.startAt.add(const Duration(hours: 6));
      await UpdateEventTool(service, notifications).execute(
        const ToolContext(),
        {
          'id': event.id,
          'start_at': start.toIso8601String(),
          'end_at': event.endAt.toIso8601String(),
        },
      );
      final stored = await service.getEvent(event.id);
      expect(stored!.endAt, start.add(const Duration(hours: 1)));
    });

    test(
      'rejects an update with no fields before calling the service',
      () async {
        await expectLater(
          UpdateEventTool(
            service,
            notifications,
          ).execute(const ToolContext(), {'id': event.id}),
          throwsA(isA<ToolValidationException>()),
        );
      },
    );

    test('rejects missing and deleted events safely', () async {
      await expectLater(
        UpdateEventTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing', 'title': 'x'}),
        throwsA(isA<ToolExecutionException>()),
      );

      await service.deleteEvent(event.id);
      await expectLater(
        UpdateEventTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': event.id, 'title': 'x'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('maps domain validation to a structured, id-free error', () async {
      Object? failure;
      try {
        await UpdateEventTool(service, notifications).execute(
          const ToolContext(),
          {
            'id': event.id,
            'start_at': now.add(const Duration(hours: 5)).toIso8601String(),
            'end_at': now.add(const Duration(hours: 4)).toIso8601String(),
          },
        );
      } catch (error) {
        failure = error;
      }

      expect(failure, isA<ToolValidationException>());
      expect((failure! as ToolException).message, isNot(contains(event.id)));
      expect((await service.getEvent(event.id))!.startAt, event.startAt);
    });

    test('does not write after cancellation', () async {
      final token = ToolCancellation()..cancel();

      await expectLater(
        UpdateEventTool(service, notifications).execute(
          ToolContext(cancellation: token),
          {'id': event.id, 'title': 'Changed'},
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect((await service.getEvent(event.id))!.title, 'Old');
    });
  });

  group('delete_event', () {
    test('soft-deletes the event and returns its summary', () async {
      final event = await service.createEvent(
        title: 'Temp',
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );

      final result = await DeleteEventTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': event.id});

      expect(result.toJson(), containsPair('id', event.id));
      expect(result.toJson()['deleted'], isTrue);
      expect(await service.getEvent(event.id), isNull);
      expect(await database.scheduleEventDao.findById(event.id), isNotNull);
    });

    test('rejects a missing event', () async {
      await expectLater(
        DeleteEventTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('does not delete after cancellation', () async {
      final event = await service.createEvent(
        title: 'Keep',
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );
      final token = ToolCancellation()..cancel();

      await expectLater(
        DeleteEventTool(
          service,
          notifications,
        ).execute(ToolContext(cancellation: token), {'id': event.id}),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(await service.getEvent(event.id), isNotNull);
    });
  });
}
