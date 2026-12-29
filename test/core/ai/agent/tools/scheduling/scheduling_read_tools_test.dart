import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/list_upcoming_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/read_event_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/read_reminder_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/read_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../../../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  late DateTime now;

  /// A reminder time that is still to come.
  final trigger = DateTime.utc(2026, 1, 1, 18);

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
  });

  tearDown(() async {
    await database.close();
  });

  group('list_upcoming', () {
    test('returns bounded upcoming items ordered by instant', () async {
      final event = await service.createEvent(
        title: 'Standup',
        startAt: now.add(const Duration(hours: 1)),
        endAt: now.add(const Duration(hours: 2)),
      );
      final todo = await service.createTodo(
        title: 'Buy milk',
        dueAt: now.add(const Duration(hours: 2)),
      );
      final reminder = await service.createReminder(
        title: 'Call back',
        triggerAt: now.add(const Duration(hours: 3)),
      );

      final result = await ListUpcomingTool(service)
          .execute(const ToolContext(), const {});
      final output = result.toJson();
      final items = output['items'] as List;

      expect(items, hasLength(3));
      expect(items.map((item) => (item as Map)['kind']), [
        'event',
        'todo',
        'reminder',
      ]);
      expect(items[0], containsPair('id', event.id));
      expect(items[1], containsPair('id', todo.id));
      expect(items[2], containsPair('id', reminder.id));
      expect(
        items.map((item) => (item as Map)['at']),
        everyElement(endsWith('Z')),
      );
      expect(output['count'], 3);
      expect(output['untrusted_content_notice'], isNotEmpty);
    });

    test('honors the limit and the requested range', () async {
      for (var i = 1; i <= 3; i++) {
        await service.createTodo(
          title: 'Todo $i',
          dueAt: now.add(Duration(hours: i)),
        );
      }
      await service.createTodo(
        title: 'Later',
        dueAt: now.add(const Duration(days: 10)),
      );

      final result = await ListUpcomingTool(service)
          .execute(const ToolContext(), {
            'from': now.toIso8601String(),
            'to': now.add(const Duration(days: 1)).toIso8601String(),
            'limit': 2,
          });
      final items = result.toJson()['items'] as List;

      expect(items, hasLength(2));
      expect(items.map((item) => (item as Map)['title']), ['Todo 1', 'Todo 2']);
    });

    test('never mutates the stored rows', () async {
      await service.createEvent(
        title: 'Standup',
        startAt: now.add(const Duration(hours: 1)),
        endAt: now.add(const Duration(hours: 2)),
      );
      await service.createTodo(title: 'Buy milk', dueAt: now);
      final eventsBefore = await database.scheduleEventDao.getActiveEvents();
      final todosBefore = await database.todoItemDao.getActiveTodos();

      await ListUpcomingTool(service).execute(const ToolContext(), const {});

      final eventsAfter = await database.scheduleEventDao.getActiveEvents();
      final todosAfter = await database.todoItemDao.getActiveTodos();
      expect(eventsAfter, hasLength(eventsBefore.length));
      expect(todosAfter, hasLength(todosBefore.length));
      expect(eventsAfter.single.updatedAt, eventsBefore.single.updatedAt);
      expect(todosAfter.single.updatedAt, todosBefore.single.updatedAt);
    });

    test('an end date without a time includes that whole day', () async {
      final start = DateTime(now.year, now.month, now.day + 3, 15);
      await service.createEvent(
        title: 'Sunday lunch',
        startAt: start,
        endAt: start.add(const Duration(hours: 1)),
      );
      final day = start.toIso8601String().substring(0, 10);
      final result = await ListUpcomingTool(service)
          .execute(const ToolContext(), {'from': day, 'to': day});
      expect(result.toJson()['items'], hasLength(1));
    });

    test('rejects malformed instants and an inverted range', () async {
      final tool = ListUpcomingTool(service);

      await expectLater(
        tool.execute(const ToolContext(), const {'from': 'not-a-date'}),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        tool.execute(const ToolContext(), const {'to': 5}),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        tool.execute(const ToolContext(), {
          'from': now.toIso8601String(),
          'to': now.subtract(const Duration(hours: 1)).toIso8601String(),
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test(
      'reports an out-of-range limit through the shared validator',
      () async {
        final tool = ListUpcomingTool(service);
        // The service also rejects it; the tool schema is the first gate.
        await expectLater(
          tool.execute(const ToolContext(), const {'limit': 0}),
          throwsA(isA<ToolValidationException>()),
        );
      },
    );
  });

  group('read_event', () {
    test('reads an active event with bounded text and a notice', () async {
      final event = await service.createEvent(
        title: 'Planning',
        description: 'Quarterly planning',
        location: 'Room 4',
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );

      final result = await ReadEventTool(service)
          .execute(const ToolContext(), {'id': event.id});
      final output = result.toJson();

      expect(output['id'], event.id);
      expect(output['title'], 'Planning');
      expect(output['description'], 'Quarterly planning');
      expect(output['description_truncated'], isFalse);
      expect(output['location'], 'Room 4');
      expect(output['start_at'], now.toIso8601String());
      expect(
        output['end_at'],
        now.add(const Duration(hours: 1)).toIso8601String(),
      );
      expect(output['untrusted_content_notice'], isNotEmpty);
    });

    test('truncates oversized descriptions', () async {
      final event = await service.createEvent(
        title: 'Long',
        description: 'x' * 5000,
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );

      final result = await ReadEventTool(service)
          .execute(const ToolContext(), {'id': event.id});
      final output = result.toJson();

      expect(output['description_truncated'], isTrue);
      expect((output['description'] as String).length, 1000);
    });

    test('rejects missing and deleted events', () async {
      await expectLater(
        ReadEventTool(service).execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );

      final event = await service.createEvent(
        title: 'Gone',
        startAt: now,
        endAt: now.add(const Duration(hours: 1)),
      );
      await service.deleteEvent(event.id);

      await expectLater(
        ReadEventTool(service).execute(const ToolContext(), {'id': event.id}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('read_reminder', () {
    test('reads an active reminder with its parent links', () async {
      final todo = await service.createTodo(title: 'Parent');
      final reminder = await service.createReminder(
        triggerAt: trigger,
        todoId: todo.id,
      );

      final result = await ReadReminderTool(service)
          .execute(const ToolContext(), {'id': reminder.id});
      final output = result.toJson();

      expect(output['id'], reminder.id);
      expect(output['trigger_at'], trigger.toIso8601String());
      expect(output['todo_id'], todo.id);
      expect(output['event_id'], isNull);
      expect(output['untrusted_content_notice'], isNotEmpty);
    });

    test('rejects a missing reminder', () async {
      await expectLater(
        ReadReminderTool(service)
            .execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('read_todo', () {
    test('reads an active todo including its completion state', () async {
      final todo = await service.createTodo(
        title: 'File taxes',
        details: 'Use the portal',
        dueAt: now,
      );
      final completed = await service.completeTodo(todo.id);

      final result = await ReadTodoTool(service)
          .execute(const ToolContext(), {'id': todo.id});
      final output = result.toJson();

      expect(output['id'], todo.id);
      expect(output['title'], 'File taxes');
      expect(output['details'], 'Use the portal');
      expect(output['due_at'], now.toIso8601String());
      expect(output['completed_at'], completed.completedAt!.toIso8601String());
      expect(output['untrusted_content_notice'], isNotEmpty);
    });

    test('rejects a deleted todo', () async {
      final todo = await service.createTodo(title: 'Gone');
      await service.deleteTodo(todo.id);

      await expectLater(
        ReadTodoTool(service).execute(const ToolContext(), {'id': todo.id}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });
}
