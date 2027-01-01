import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/todos/pages/todos_page.dart';
import 'package:latentspace/features/todos/providers/todos_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SchedulingService service;
  final now = DateTime(2026, 5, 6, 10);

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

  Future<void> pump(
    WidgetTester tester, {
    List<Override> overrides = const [],
    double textScale = 1,
    double width = 420,
  }) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          schedulingServiceProvider.overrideWithValue(service),
          plannerClockProvider.overrideWithValue(() => now),
          ...overrides,
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const TodosPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final field = find.byKey(const ValueKey('todo-add-field'));
  final save = find.byKey(const ValueKey('todo-list-save'));

  testWidgets('says what appears here, and adds the first to-do', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('No to-dos yet'), findsOneWidget);

    await tester.enterText(field, '  Buy stamps ');
    await tap(tester, find.byKey(const ValueKey('todo-add')));

    expect(find.text('Buy stamps'), findsOneWidget);
    expect(find.text('No to-dos yet'), findsNothing);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await close(tester);
  });

  testWidgets('shows due dates and marks what is overdue', (tester) async {
    await service.createTodo(title: 'Late', dueAt: DateTime(2026, 5, 5, 9));
    await service.createTodo(title: 'Soon', dueAt: DateTime(2026, 5, 6, 18));
    await service.createTodo(title: 'Whenever');
    await pump(tester);

    expect(find.textContaining('Due Yesterday'), findsOneWidget);
    expect(find.textContaining('Due Today'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Late'), lessThan(top('Soon')));
    expect(top('Soon'), lessThan(top('Whenever')));
    await close(tester);
  });

  testWidgets('keeps a to-do that is due far ahead in reach', (tester) async {
    await service.createTodo(title: 'Plan', dueAt: DateTime(2027, 4, 1, 9));
    await pump(tester);

    expect(find.text('Plan'), findsOneWidget);
    expect(find.textContaining('1 Apr'), findsOneWidget);
    await close(tester);
  });

  testWidgets('orders to-dos without a date by creation, not by id', (
    tester,
  ) async {
    for (final (id, title, hour) in [
      ('a-newer', 'Newer', 9),
      ('z-older', 'Older', 8),
    ]) {
      await database.todoItemDao.insertTodo(
        TodoItemsCompanion.insert(
          id: id,
          title: title,
          createdAt: DateTime(2026, 5, 6, hour),
          updatedAt: DateTime(2026, 5, 6, hour),
        ),
      );
    }
    await pump(tester);

    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Older'), lessThan(top('Newer')));
    await close(tester);
  });

  testWidgets('completes with undo, and reopens from the completed ones', (
    tester,
  ) async {
    final todo = await service.createTodo(title: 'Water the plants');
    await pump(tester);
    final box = find.byKey(ValueKey('todo-check-${todo.id}'));
    Future<bool> isDone() async =>
        (await service.getTodo(todo.id))!.completedAt != null;

    await tap(tester, box);
    expect(await isDone(), isTrue);
    expect(find.text('All done'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(await isDone(), isFalse);

    await tap(tester, box);
    expect(box, findsNothing);
    await tap(tester, find.byKey(const ValueKey('todos-completed')));
    expect(tester.widget<Checkbox>(box).value, isTrue);
    await tap(tester, box);
    expect(await isDone(), isFalse);
    await close(tester);
  });

  testWidgets('a new list is shown and gets what is added', (tester) async {
    await service.createTodo(title: 'Elsewhere');
    await pump(tester);
    await tap(tester, find.byKey(const ValueKey('todo-list-new')));
    await tap(tester, save);
    expect(find.text('Give the list a name.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('todo-list-name')),
      'Groceries',
    );
    await tap(tester, save);

    expect(find.text('Elsewhere'), findsNothing);
    await tester.enterText(field, 'Oat milk');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final list = (await service.listTodoLists()).single;
    final todos = await service.listOpenTodos();
    expect(todos.singleWhere((t) => t.title == 'Oat milk').listId, list.id);
    await tap(tester, find.byKey(const ValueKey('todo-list-all')));
    expect(find.text('Elsewhere'), findsOneWidget);
    await close(tester);
  });

  testWidgets('renames a list, but not to a name in use', (tester) async {
    await service.createList('Home');
    final list = await service.createList('Work');
    await pump(tester);
    await tap(tester, find.byKey(ValueKey('todo-list-${list.id}')));
    await tap(tester, find.byKey(const ValueKey('todo-list-menu')));
    await tap(tester, find.text('Rename list'));
    final name = find.byKey(const ValueKey('todo-list-name'));
    await tester.enterText(name, 'home');
    await tap(tester, save);
    expect(find.text('Another list has this name.'), findsOneWidget);
    await tester.enterText(name, 'Office');
    await tap(tester, save);

    expect((await service.getList(list.id))!.name, 'Office');
    await close(tester);
  });

  testWidgets('deleting a list keeps its to-dos, and undo restores it', (
    tester,
  ) async {
    final list = await service.createList('Work');
    await service.createTodo(title: 'Report', listId: list.id);
    await pump(tester);
    await tap(tester, find.byKey(ValueKey('todo-list-${list.id}')));
    await tap(tester, find.byKey(const ValueKey('todo-list-menu')));
    await tap(tester, find.text('Delete list'));
    await tap(tester, find.byKey(const ValueKey('todos-delete-confirm')));

    expect(await service.listTodoLists(), isEmpty);
    expect(find.text('Report'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect((await service.listTodoLists()).single.id, list.id);
    await close(tester);
  });

  testWidgets('moves a to-do to a list and out of it again', (tester) async {
    final list = await service.createList('Work');
    final todo = await service.createTodo(title: 'Report');
    await pump(tester);

    for (final (choice, expected) in [('Work', list.id), ('No list', null)]) {
      await tap(tester, find.text('Report'));
      await tap(tester, find.byKey(const ValueKey('planner-list-field')));
      await tap(tester, find.text(choice).last);
      await tap(tester, find.byKey(const ValueKey('planner-save')));
      expect((await service.getTodo(todo.id))!.listId, expected);
    }
    await close(tester);
  });

  testWidgets('deletes after a question, and undo restores', (tester) async {
    final todo = await service.createTodo(title: 'Report');
    await pump(tester);
    await tap(tester, find.text('Report'));
    await tap(tester, find.byKey(const ValueKey('planner-form-delete')));
    await tap(tester, find.byKey(const ValueKey('todos-delete-confirm')));
    expect(await service.getTodo(todo.id), isNull);
    await tap(tester, find.text('Undo'));
    expect(await service.getTodo(todo.id), isNotNull);
    await close(tester);
  });

  testWidgets('a load error says nothing changed and offers a retry', (
    tester,
  ) async {
    await pump(
      tester,
      overrides: [
        todosProvider.overrideWith((ref) => throw StateError('secret')),
      ],
    );
    expect(find.text('To-dos are unavailable'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    await close(tester);
  });

  testWidgets('large text fits at every width, with full touch targets', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final list = await service.createList('A list with quite a long name');
    await service.createTodo(
      title: 'A to-do with a title that needs more than one line',
      dueAt: DateTime(2026, 5, 5),
      listId: list.id,
    );
    for (final width in [360.0, 700.0, 1100.0]) {
      await pump(tester, textScale: 2, width: width);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
    await close(tester);
  });
}
