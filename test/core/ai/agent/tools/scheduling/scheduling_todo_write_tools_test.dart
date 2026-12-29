import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/complete_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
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
    notifications = createTestNotificationService(database, clock: () => now);
  });

  tearDown(() async {
    await database.close();
  });

  group('create_todo', () {
    test('creates a todo and returns a bounded summary', () async {
      final result = await CreateTodoTool(service)
          .execute(const ToolContext(), {
            'title': '  Buy milk  ',
            'details': 'Two bottles',
            'due_at': now.toIso8601String(),
          });
      final output = result.toJson();

      expect(output['id'], isA<String>());
      expect(output['title'], 'Buy milk');
      expect(output['created'], isTrue);
      expect(output.containsKey('details'), isFalse);
      final stored = await service.getTodo(output['id']! as String);
      expect(stored!.title, 'Buy milk');
      expect(stored.details, 'Two bottles');
      expect(stored.dueAt, now);
    });

    test('rejects a blank title without writing', () async {
      await expectLater(
        CreateTodoTool(service)
            .execute(const ToolContext(), const {'title': '   '}),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.todoItemDao.getActiveTodos(), isEmpty);
    });

    test('does not write after cancellation', () async {
      final token = ToolCancellation()..cancel();

      await expectLater(
        CreateTodoTool(service).execute(
          ToolContext(cancellation: token),
          const {'title': 'Cancelled'},
        ),
        throwsA(isA<ToolCancelledException>()),
      );
      expect(await database.todoItemDao.getActiveTodos(), isEmpty);
    });
  });

  group('update_todo', () {
    late TodoItem todo;

    setUp(() async {
      todo = await service.createTodo(title: 'Old', details: 'Old details');
    });

    test('updates supplied fields only', () async {
      final result = await UpdateTodoTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': todo.id, 'title': 'New'});

      expect(result.toJson()['title'], 'New');
      expect(result.toJson()['updated'], isTrue);
      final stored = await service.getTodo(todo.id);
      expect(stored!.title, 'New');
      expect(stored.details, 'Old details');
    });

    test('rejects an update with no fields', () async {
      await expectLater(
        UpdateTodoTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': todo.id}),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('rejects a missing todo', () async {
      await expectLater(
        UpdateTodoTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing', 'title': 'x'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });

  group('complete_todo', () {
    test('completes the todo and disables linked reminders', () async {
      final todo = await service.createTodo(title: 'Finish report');
      final reminder = await service.createReminder(
        triggerAt: trigger,
        todoId: todo.id,
      );

      final result = await CompleteTodoTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': todo.id});

      expect(result.toJson()['id'], todo.id);
      expect(result.toJson()['completed'], isTrue);
      final stored = await service.getTodo(todo.id);
      expect(stored!.completedAt, now);
      expect(await service.getReminder(reminder.id), isNull);
    });

    test('rejects an already completed todo as a structured error', () async {
      final todo = await service.createTodo(title: 'Done');
      await service.completeTodo(todo.id);

      await expectLater(
        CompleteTodoTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': todo.id}),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('rejects a missing todo', () async {
      await expectLater(
        CompleteTodoTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('does not complete after cancellation', () async {
      final todo = await service.createTodo(title: 'Keep');
      final token = ToolCancellation()..cancel();

      await expectLater(
        CompleteTodoTool(
          service,
          notifications,
        ).execute(ToolContext(cancellation: token), {'id': todo.id}),
        throwsA(isA<ToolCancelledException>()),
      );
      expect((await service.getTodo(todo.id))!.completedAt, isNull);
    });
  });

  group('delete_todo', () {
    test('soft-deletes the todo and disables linked reminders', () async {
      final todo = await service.createTodo(title: 'Temp');
      final reminder = await service.createReminder(
        triggerAt: trigger,
        todoId: todo.id,
      );

      final result = await DeleteTodoTool(
        service,
        notifications,
      ).execute(const ToolContext(), {'id': todo.id});

      expect(result.toJson()['deleted'], isTrue);
      expect(await service.getTodo(todo.id), isNull);
      expect(await database.todoItemDao.findById(todo.id), isNotNull);
      expect(await service.getReminder(reminder.id), isNull);
    });

    test('rejects a missing todo', () async {
      await expectLater(
        DeleteTodoTool(
          service,
          notifications,
        ).execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });
}
