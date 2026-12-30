import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_todo_list_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/create_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/delete_todo_list_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/list_todos_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/rename_todo_list_tool.dart';
import 'package:latentspace/core/ai/agent/tools/scheduling/update_todo_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_cancellation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';

import '../../../../../helpers/test_database.dart';
import 'notification_test_support.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  final now = DateTime.utc(2026, 1, 1, 12);

  setUp(() {
    database = createTestDatabase();
    service = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
  });
  tearDown(() => database.close());

  Future<Map<String, Object?>> run(
    AgentTool tool, [
    Map<String, Object?> arguments = const {},
  ]) async => (await tool.execute(const ToolContext(), arguments)).toJson();

  Matcher fails<T>() => throwsA(isA<T>());

  test('a to-do goes into the named list, new or not', () async {
    for (final (title, list) in [
      ('Milk', 'Groceries'),
      ('Eggs', 'groceries'),
    ]) {
      final result = await run(CreateTodoTool(service), {
        'title': title,
        'list': list,
      });
      expect(result['list'], 'Groceries');
    }
    final list = (await service.listTodoLists()).single;
    expect(
      (await service.listOpenTodos()).map((todo) => todo.listId),
      everyElement(list.id),
    );
  });

  test('a to-do moves to another list', () async {
    final todo = await service.createTodo(title: 'Milk');
    final tool = UpdateTodoTool(
      service,
      createTestNotificationService(database, clock: () => now),
    );
    final result = await run(tool, {'id': todo.id, 'list': 'Shop'});
    expect(result['list'], 'Shop');
    expect((await service.getTodo(todo.id))!.listId, isNotNull);
  });

  test('a to-do loses its date or list, and opens again', () async {
    final work = await service.createList('Work');
    final todo = await service.createTodo(
      title: 'Report',
      dueAt: now.add(const Duration(days: 1)),
      listId: work.id,
    );
    final tool = UpdateTodoTool(
      service,
      createTestNotificationService(database, clock: () => now),
    );

    await run(tool, {'id': todo.id, 'remove': 'due_at'});
    expect((await service.getTodo(todo.id))!.dueAt, isNull);
    expect((await service.getTodo(todo.id))!.listId, work.id);
    await run(tool, {'id': todo.id, 'remove': 'list'});
    expect((await service.getTodo(todo.id))!.listId, isNull);

    await service.completeTodo(todo.id);
    final found = await tool.findTargets('report');
    expect(found.items.single.id, todo.id);
    for (final done in [false, false, true]) {
      await run(tool, {'id': todo.id, 'is_done': done});
      expect(
        (await service.getTodo(todo.id))!.completedAt,
        done ? isNotNull : isNull,
      );
    }
  });

  test('to-dos are listed with their list, or for one list', () async {
    final work = await service.createList('Work');
    await service.createTodo(title: 'Report', listId: work.id);
    await service.createTodo(title: 'Milk');
    final done = await service.createTodo(title: 'Mail', listId: work.id);
    await service.completeTodo(done.id);

    final all = await run(ListTodosTool(service));
    expect(all['count'], 2);
    expect(all['lists'], ['Work']);
    expect(
      {for (final item in all['items']! as List) item['title']: item['list']},
      {'Report': 'Work', 'Milk': null},
    );

    final some = await run(ListTodosTool(service), {
      'list': 'work',
      'include_done': true,
    });
    expect([
      for (final item in some['items']! as List) item['title'],
    ], unorderedEquals(['Report', 'Mail']));
  });

  test('says when more to-dos exist than it lists', () async {
    for (var index = 0; index < 3; index++) {
      await service.createTodo(title: 'Item $index');
    }
    final result = await run(ListTodosTool(service), {'limit': 2});
    expect(result['items'], hasLength(2));
    expect(result['count'], 3);
    expect(result['truncated'], isTrue);
  });

  test('an unknown list is refused with the names that exist', () async {
    await service.createList('Work');
    await expectLater(
      run(ListTodosTool(service), {'list': 'Garden'}),
      throwsA(
        isA<ToolValidationException>().having(
          (error) => error.message,
          'message',
          contains('Work'),
        ),
      ),
    );
  });

  test('lists are created, renamed and deleted', () async {
    final id = (await run(CreateTodoListTool(service), {'name': 'Work'}))['id'];
    await expectLater(
      run(CreateTodoListTool(service), {'name': 'work'}),
      fails<ToolValidationException>(),
    );
    final renamed = await run(RenameTodoListTool(service), {
      'id': id,
      'name': 'Office',
    });
    expect(renamed['name'], 'Office');

    final todo = await service.createTodo(title: 'Mail', listId: '$id');
    final tool = DeleteTodoListTool(service);
    expect(await tool.targetName({'id': id}), 'Office');
    expect((await run(tool, {'id': id}))['deleted'], isTrue);
    expect(await service.getTodo(todo.id), isNotNull);
    await expectLater(run(tool, {'id': id}), fails<ToolExecutionException>());
  });

  test('a cancelled request changes nothing', () async {
    final list = await service.createList('Work');
    final cancelled = ToolContext(cancellation: ToolCancellation()..cancel());
    for (final (tool, arguments) in <(AgentTool, Map<String, Object?>)>[
      (CreateTodoTool(service), {'title': 'Milk', 'list': 'Shop'}),
      (CreateTodoListTool(service), {'name': 'Shop'}),
      (RenameTodoListTool(service), {'id': list.id, 'name': 'Shop'}),
      (DeleteTodoListTool(service), {'id': list.id}),
    ]) {
      await expectLater(tool.execute(cancelled, arguments), throwsA(anything));
    }
    expect((await service.listTodoLists()).single.name, 'Work');
    expect(await service.listOpenTodos(), isEmpty);
  });
}
