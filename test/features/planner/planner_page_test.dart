import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/planner/widgets/planner_item_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../core/ai/agent/tools/scheduling/notification_test_support.dart';
import '../../core/notifications/fake_notification_gateway.dart';
import '../../helpers/test_database.dart';
import 'agenda_view_override.dart';

void main() {
  late AppDatabase database;
  late SchedulingService scheduling;
  late DateTime now;

  setUpAll(() {
    tzdata.initializeTimeZones();
  });

  setUp(() {
    database = createTestDatabase();
    now = DateTime(2026, 12, 22, 10);
    scheduling = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<TodoItem> seedTodo(String title, {DateTime? dueAt}) =>
      scheduling.createTodo(title: title, dueAt: dueAt);

  Future<void> pumpPlanner(
    WidgetTester tester, {
    List<Override> overrides = const [],
    double textScale = 1,
    bool alwaysUse24HourFormat = true,
  }) async {
    // These tests are about the agenda; calendar_page_test.dart has the rest.
    tester.view.physicalSize = const Size(520, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          plannerClockProvider.overrideWithValue(() => now),
          opensAgendaView,
          ...overrides,
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              alwaysUse24HourFormat: alwaysUse24HourFormat,
            ),
            child: child!,
          ),
          home: const Scaffold(body: PlannerPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> openAddSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('planner-add')));
    await tester.pumpAndSettle();
  }

  Future<void> saveSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('planner-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('shows a friendly empty state when nothing is planned', (
    tester,
  ) async {
    await pumpPlanner(tester);

    expect(find.text('Nothing planned yet'), findsOneWidget);
    expect(find.text('Add your first item'), findsOneWidget);
    expect(find.byType(PlannerItemTile), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('groups the upcoming list by day', (tester) async {
    await seedTodo('Pay rent', dueAt: DateTime(2026, 12, 22, 18));
    await seedTodo('Buy milk', dueAt: DateTime(2026, 12, 23, 9));

    await pumpPlanner(tester);

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('Pay rent'), findsOneWidget);
    expect(find.text('Buy milk'), findsOneWidget);
    expect(find.byType(PlannerItemTile), findsNWidgets(2));

    await disposeApp(tester);
  });

  testWidgets('shows a linked reminder once with its parent as subtitle', (
    tester,
  ) async {
    final event = await scheduling.createEvent(
      title: 'Dentist appointment',
      startAt: DateTime(2026, 12, 22, 15),
      endAt: DateTime(2026, 12, 22, 16),
    );
    await scheduling.createReminder(
      title: 'Leave for dentist',
      triggerAt: DateTime(2026, 12, 22, 14, 30),
      eventId: event.id,
    );

    await pumpPlanner(tester);

    expect(find.text('Leave for dentist'), findsOneWidget);
    expect(find.text('Dentist appointment'), findsNWidgets(2));
    expect(find.byType(PlannerItemTile), findsNWidgets(2));

    await disposeApp(tester);
  });

  testWidgets('creates an event from the add sheet', (tester) async {
    await pumpPlanner(tester);
    await openAddSheet(tester);

    await tester.tap(find.byKey(const ValueKey('planner-type-event')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Team sync',
    );
    await saveSheet(tester);

    expect(find.text('Team sync'), findsOneWidget);
    final events = await database.scheduleEventDao.getActiveEvents();
    expect(events.single.title, 'Team sync');

    await disposeApp(tester);
  });

  testWidgets('rejects an empty title without saving', (tester) async {
    await pumpPlanner(tester);
    await openAddSheet(tester);

    await saveSheet(tester);

    expect(find.text('Give it a title.'), findsOneWidget);
    expect(await database.todoItemDao.getActiveTodos(), isEmpty);

    await disposeApp(tester);
  });

  testWidgets('edits an item from its row', (tester) async {
    final todo = await seedTodo(
      'Draft plan',
      dueAt: DateTime(2026, 12, 22, 18),
    );

    await pumpPlanner(tester);
    await tester.tap(find.byKey(ValueKey('planner-item-todo:${todo.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Final plan',
    );
    await saveSheet(tester);

    expect(find.text('Final plan'), findsOneWidget);
    expect(find.text('Draft plan'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('completes a todo and offers undo', (tester) async {
    final todo = await seedTodo(
      'Water plants',
      dueAt: DateTime(2026, 12, 22, 18),
    );

    await pumpPlanner(tester);
    await tester.tap(find.byKey(ValueKey('planner-complete-todo:${todo.id}')));
    await tester.pumpAndSettle();

    expect(find.text('Water plants'), findsNothing);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('Water plants'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('deletes an item only after confirmation', (tester) async {
    final todo = await seedTodo('Old task', dueAt: DateTime(2026, 12, 22, 18));

    await pumpPlanner(tester);
    await tester.tap(find.byKey(ValueKey('planner-menu-todo:${todo.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete item?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('planner-delete-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Old task'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('planner-menu-todo:${todo.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planner-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('Old task'), findsNothing);
    expect(await database.todoItemDao.getActiveTodos(), isEmpty);

    await disposeApp(tester);
  });

  testWidgets('filters by item type', (tester) async {
    await seedTodo('A todo', dueAt: DateTime(2026, 12, 22, 18));
    await scheduling.createReminder(
      title: 'A reminder',
      triggerAt: DateTime(2026, 12, 22, 12),
    );

    await pumpPlanner(tester);
    await tester.tap(find.byKey(const ValueKey('planner-filter-reminders')));
    await tester.pumpAndSettle();

    expect(find.text('A reminder'), findsOneWidget);
    expect(find.text('A todo'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('keeps an undated todo visible under Anytime', (tester) async {
    await seedTodo('Someday task');

    await pumpPlanner(tester);

    expect(find.text('Anytime'), findsOneWidget);
    expect(find.text('Someday task'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('shows a safe error state without raw exception text', (
    tester,
  ) async {
    await pumpPlanner(
      tester,
      overrides: [
        plannerAgendaProvider.overrideWith(
          (ref) => Future<PlannerAgendaData>.error(
            StateError('raw database failure'),
          ),
        ),
      ],
    );

    expect(find.text('Your calendar could not be loaded'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('raw database failure'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('stays readable at a large text scale', (tester) async {
    await seedTodo('Pay rent', dueAt: DateTime(2026, 12, 22, 18));
    await scheduling.createReminder(
      title: 'Call the bank',
      triggerAt: DateTime(2026, 12, 22, 12),
    );

    await pumpPlanner(tester, textScale: 2);

    expect(find.text('Pay rent'), findsOneWidget);
    expect(find.text('Call the bank'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await disposeApp(tester);
  });

  testWidgets('creates a reminder from the add sheet', (tester) async {
    await pumpPlanner(
      tester,
      overrides: [schedulingServiceProvider.overrideWithValue(scheduling)],
    );
    await openAddSheet(tester);

    await tester.tap(find.byKey(const ValueKey('planner-type-reminder')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Call mom',
    );
    await saveSheet(tester);

    expect(find.text('Call mom'), findsOneWidget);
    final stored = await database.reminderDao.getPendingReminders();
    expect(stored.single.title, 'Call mom');

    await disposeApp(tester);
  });

  testWidgets('lists a missed reminder first, except under other filters', (
    tester,
  ) async {
    await seedTodo('Pay rent', dueAt: now.add(const Duration(hours: 2)));
    await scheduling.createReminder(
      title: 'Call mom',
      triggerAt: now.add(const Duration(minutes: 1)),
    );
    now = now.add(const Duration(minutes: 30));
    await pumpPlanner(tester);

    expect(find.text('Missed'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Call mom')).dy,
      lessThan(tester.getTopLeft(find.text('Pay rent')).dy),
    );

    await tester.tap(find.byKey(const ValueKey('planner-filter-todos')));
    await tester.pumpAndSettle();
    expect(find.text('Missed'), findsNothing);
    await disposeApp(tester);
  });

  group('a reminder that cannot alert', () {
    Future<void> addReminder(
      WidgetTester tester, {
      List<Override> overrides = const [],
    }) async {
      await pumpPlanner(
        tester,
        overrides: [
          schedulingServiceProvider.overrideWithValue(scheduling),
          ...overrides,
        ],
      );
      await openAddSheet(tester);
      await tester.tap(find.byKey(const ValueKey('planner-type-reminder')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('planner-title-field')),
        'Call mom',
      );
    }

    testWidgets('is refused with a reason when its time has passed', (
      tester,
    ) async {
      await addReminder(tester);
      now = now.add(const Duration(days: 1));

      await saveSheet(tester);

      expect(
        find.text('That time has already passed. Choose a later one.'),
        findsOneWidget,
      );
      expect(await database.reminderDao.getPendingReminders(), isEmpty);
      await disposeApp(tester);
    });

    testWidgets('is saved with a warning when notifications are off', (
      tester,
    ) async {
      final notifications = createTestNotificationService(
        database,
        clock: () => now,
        gateway: FakeNotificationGateway(
          permissionGranted: false,
          grantOnRequest: false,
        ),
      );
      await notifications.initialize();
      await addReminder(
        tester,
        overrides: [
          reminderNotificationServiceProvider.overrideWithValue(notifications),
        ],
      );

      await saveSheet(tester);

      expect(find.textContaining('it will not alert you'), findsOneWidget);
      expect(await database.reminderDao.getPendingReminders(), hasLength(1));
      await disposeApp(tester);
    });
  });

  testWidgets('shows a safe message when a save fails', (tester) async {
    await pumpPlanner(
      tester,
      overrides: [
        schedulingServiceProvider.overrideWithValue(
          _FailingTodoService(database),
        ),
      ],
    );
    await openAddSheet(tester);
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Will fail',
    );
    await saveSheet(tester);

    expect(
      find.text('This item could not be saved. Your changes were not applied.'),
      findsOneWidget,
    );
    expect(find.textContaining('raw write failure'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);
    expect(await database.todoItemDao.getActiveTodos(), isEmpty);

    await disposeApp(tester);
  });

  testWidgets('clears a todo due date from the edit sheet', (tester) async {
    final todo = await seedTodo('Pay rent', dueAt: DateTime(2026, 12, 22, 18));

    await pumpPlanner(tester);
    await tester.tap(find.byKey(ValueKey('planner-item-todo:${todo.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear Due date'));
    await tester.pumpAndSettle();

    expect(find.text('No due date'), findsOneWidget);

    await saveSheet(tester);

    final row = await database.todoItemDao.findById(todo.id);
    expect(row!.dueAt, isNull);
    expect(find.text('Anytime'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('edits an event from its row', (tester) async {
    await scheduling.createEvent(
      title: 'Team sync',
      startAt: DateTime(2026, 12, 22, 15),
      endAt: DateTime(2026, 12, 22, 16),
    );

    await pumpPlanner(tester);
    await tester.tap(find.text('Team sync'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Team sync v2',
    );
    await saveSheet(tester);

    expect(find.text('Team sync v2'), findsOneWidget);
    final events = await database.scheduleEventDao.getActiveEvents();
    expect(events.single.title, 'Team sync v2');

    await disposeApp(tester);
  });

  testWidgets('edits a reminder from its row', (tester) async {
    await scheduling.createReminder(
      title: 'Call the bank',
      triggerAt: DateTime(2026, 12, 22, 12),
    );

    await pumpPlanner(tester);
    await tester.tap(find.text('Call the bank'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('planner-title-field')),
      'Call the bank back',
    );
    await saveSheet(tester);

    expect(find.text('Call the bank back'), findsOneWidget);
    final reminders = await database.reminderDao.getPendingReminders();
    expect(reminders.single.title, 'Call the bank back');

    await disposeApp(tester);
  });

  testWidgets('editing a recurring occurrence says it edits the series', (
    tester,
  ) async {
    await scheduling.createEvent(
      title: 'Weekly sync',
      startAt: DateTime(2026, 12, 20, 9),
      endAt: DateTime(2026, 12, 20, 10),
      recurrenceRule: 'FREQ=WEEKLY',
    );

    await pumpPlanner(tester);
    await tester.tap(find.text('Weekly sync').first);
    await tester.pumpAndSettle();

    expect(find.text('Edit series'), findsOneWidget);
    expect(find.text('Changes apply to the whole series.'), findsOneWidget);
    expect(find.textContaining('Sun 20 Dec'), findsNWidgets(2));

    await disposeApp(tester);
  });

  testWidgets('deleting a recurring occurrence says it deletes the series', (
    tester,
  ) async {
    await scheduling.createEvent(
      title: 'Weekly sync',
      startAt: DateTime(2026, 12, 20, 9),
      endAt: DateTime(2026, 12, 20, 10),
      recurrenceRule: 'FREQ=WEEKLY',
    );

    await pumpPlanner(tester);
    await tester.tap(find.byTooltip('Actions for Weekly sync').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete series?'), findsOneWidget);
    expect(find.textContaining('every occurrence'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('planner-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('Weekly sync'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('an event with unreadable recurrence asks to delete the event', (
    tester,
  ) async {
    await scheduling.createEvent(
      title: 'Mystery event',
      startAt: DateTime(2026, 12, 22, 15),
      endAt: DateTime(2026, 12, 22, 16),
    );

    await pumpPlanner(
      tester,
      overrides: [
        schedulingServiceProvider.overrideWithValue(
          _UnreadableEventService(database),
        ),
      ],
    );
    await tester.tap(find.byTooltip('Actions for Mystery event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete event?'), findsOneWidget);
    expect(find.text('Delete item?'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('undo reopens the todo and says reminders stay disabled', (
    tester,
  ) async {
    final todo = await seedTodo(
      'Water plants',
      dueAt: DateTime(2026, 12, 22, 18),
    );
    final reminder = await scheduling.createReminder(
      title: 'Watering time',
      triggerAt: DateTime(2026, 12, 22, 17),
      todoId: todo.id,
    );

    await pumpPlanner(tester);
    await tester.tap(find.byKey(ValueKey('planner-complete-todo:${todo.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.textContaining('reminders stay disabled'), findsOneWidget);
    final row = await database.reminderDao.findById(reminder.id);
    expect(row!.deletedAt, isNotNull);

    await disposeApp(tester);
  });

  testWidgets('undo after the page is gone reopens without a false error', (
    tester,
  ) async {
    final todo = await seedTodo(
      'Water plants',
      dueAt: DateTime(2026, 12, 22, 18),
    );

    await pumpPlanner(tester);
    await tester.tap(find.byKey(ValueKey('planner-complete-todo:${todo.id}')));
    await tester.pumpAndSettle();

    // Leave the page while its undo snackbar is still visible.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          plannerClockProvider.overrideWithValue(() => now),
          opensAgendaView,
        ],
        child: const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('The item could not be reopened.'), findsNothing);
    final row = await database.todoItemDao.findById(todo.id);
    expect(row!.completedAt, isNull);

    await disposeApp(tester);
  });

  testWidgets('shows a safe message when the item vanished before edit', (
    tester,
  ) async {
    final todo = await seedTodo('Gone soon', dueAt: DateTime(2026, 12, 22, 18));

    await pumpPlanner(
      tester,
      overrides: [
        schedulingServiceProvider.overrideWithValue(
          _VanishingTodoService(database),
        ),
      ],
    );
    await tester.tap(find.byKey(ValueKey('planner-item-todo:${todo.id}')));
    await tester.pumpAndSettle();

    expect(find.text('This item is no longer available.'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('shows a safe message when loading an item for edit fails', (
    tester,
  ) async {
    final todo = await seedTodo(
      'Unreadable',
      dueAt: DateTime(2026, 12, 22, 18),
    );

    await pumpPlanner(
      tester,
      overrides: [
        schedulingServiceProvider.overrideWithValue(
          _UnreadableTodoService(database),
        ),
      ],
    );
    await tester.tap(find.byKey(ValueKey('planner-item-todo:${todo.id}')));
    await tester.pumpAndSettle();

    expect(
      find.text('This item could not be opened. Nothing was changed.'),
      findsOneWidget,
    );
    expect(find.textContaining('raw read failure'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('shows a safe message when a delete fails', (tester) async {
    final todo = await seedTodo('Stubborn', dueAt: DateTime(2026, 12, 22, 18));

    await pumpPlanner(
      tester,
      overrides: [
        schedulingServiceProvider.overrideWithValue(
          _FailingDeleteService(database),
        ),
      ],
    );
    await tester.tap(find.byKey(ValueKey('planner-menu-todo:${todo.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('planner-delete-confirm')));
    await tester.pumpAndSettle();

    expect(
      find.text('The item could not be deleted. Nothing was removed.'),
      findsOneWidget,
    );
    expect(find.textContaining('raw delete failure'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('shows a safe message when completing fails', (tester) async {
    final todo = await seedTodo('Stuck', dueAt: DateTime(2026, 12, 22, 18));

    await pumpPlanner(
      tester,
      overrides: [
        schedulingServiceProvider.overrideWithValue(
          _FailingCompleteService(database),
        ),
      ],
    );
    await tester.tap(find.byKey(ValueKey('planner-complete-todo:${todo.id}')));
    await tester.pumpAndSettle();

    expect(
      find.text('The item could not be completed. Nothing changed.'),
      findsOneWidget,
    );
    expect(find.textContaining('raw complete failure'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('a non-todo filter hides the Anytime group', (tester) async {
    await seedTodo('Someday task');

    await pumpPlanner(tester);
    await tester.tap(find.byKey(const ValueKey('planner-filter-events')));
    await tester.pumpAndSettle();

    expect(find.text('Anytime'), findsNothing);
    expect(find.text('Someday task'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('keeps a past-dated todo reachable under Overdue', (
    tester,
  ) async {
    await seedTodo('Late task', dueAt: DateTime(2026, 12, 21, 9));

    await pumpPlanner(tester);

    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Late task'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('shows the due date of an overdue todo, not only the time', (
    tester,
  ) async {
    await seedTodo('Late task', dueAt: DateTime(2026, 12, 15, 9));

    await pumpPlanner(tester);

    expect(find.text('Overdue'), findsOneWidget);
    expect(find.textContaining('Tue 15 Dec'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('keeps a far-future todo reachable under Later', (tester) async {
    await seedTodo('Plan next year', dueAt: DateTime(2027, 4, 1, 9));

    await pumpPlanner(tester);

    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Plan next year'), findsOneWidget);
    expect(find.textContaining('1 Apr'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('orders Anytime by creation, not by id', (tester) async {
    await database.todoItemDao.insertTodo(
      TodoItemsCompanion.insert(
        id: 'a-newer',
        title: 'Newer',
        createdAt: DateTime(2026, 12, 22, 9),
        updatedAt: DateTime(2026, 12, 22, 9),
      ),
    );
    await database.todoItemDao.insertTodo(
      TodoItemsCompanion.insert(
        id: 'z-older',
        title: 'Older',
        createdAt: DateTime(2026, 12, 22, 8),
        updatedAt: DateTime(2026, 12, 22, 8),
      ),
    );

    await pumpPlanner(tester);

    expect(
      tester.getTopLeft(find.text('Older')).dy,
      lessThan(tester.getTopLeft(find.text('Newer')).dy),
    );

    await disposeApp(tester);
  });

  testWidgets('honors the 12-hour clock preference', (tester) async {
    await seedTodo('Evening', dueAt: DateTime(2026, 12, 22, 18, 30));

    await pumpPlanner(tester, alwaysUse24HourFormat: false);

    expect(find.text('6:30 PM'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('the pickers start from the injected clock', (tester) async {
    // Far from the real date, so the test cannot pass without injection.
    now = DateTime(2031, 3, 15, 10, 30);
    await pumpPlanner(tester);
    await openAddSheet(tester);

    await tester.tap(find.text('No due date'));
    await tester.pumpAndSettle();

    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(picker.initialDate, DateTime(2031, 3, 15));

    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('OK'),
      ),
    );
    await tester.pumpAndSettle();

    final timePicker = tester.widget<TimePickerDialog>(
      find.byType(TimePickerDialog),
    );
    expect(timePicker.initialTime, const TimeOfDay(hour: 10, minute: 30));

    await tester.tap(
      find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await disposeApp(tester);
  });

  testWidgets('tapping the selected kind chip keeps the chosen times', (
    tester,
  ) async {
    await pumpPlanner(tester);
    await openAddSheet(tester);

    await tester.tap(find.byKey(const ValueKey('planner-type-event')));
    await tester.pumpAndSettle();

    now = now.add(const Duration(hours: 1));
    await tester.tap(find.byKey(const ValueKey('planner-type-event')));
    await tester.pumpAndSettle();

    expect(find.textContaining('11:00'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('builds only the visible rows of a long agenda', (tester) async {
    for (var index = 0; index < 40; index++) {
      await seedTodo('Task $index', dueAt: DateTime(2026, 12, 22, 10, index));
    }

    await pumpPlanner(tester);

    final list = tester.widget<ListView>(
      find.byKey(const ValueKey('planner-agenda-list')),
    );
    expect(list.childrenDelegate, isA<SliverChildBuilderDelegate>());
    expect(find.byType(PlannerItemTile).evaluate().length, lessThan(40));

    await disposeApp(tester);
  });

  testWidgets('pull to refresh picks up items added elsewhere', (tester) async {
    await seedTodo('First', dueAt: DateTime(2026, 12, 22, 12));

    await pumpPlanner(tester);
    expect(find.text('Second'), findsNothing);

    await seedTodo('Second', dueAt: DateTime(2026, 12, 22, 13));
    await tester.fling(
      find.byKey(const ValueKey('planner-agenda-list')),
      const Offset(0, 400),
      1200,
    );
    await tester.pumpAndSettle();

    expect(find.text('Second'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('refreshes the agenda when the app resumes', (tester) async {
    await seedTodo('First', dueAt: DateTime(2026, 12, 22, 12));

    await pumpPlanner(tester);
    expect(find.text('Second'), findsNothing);

    await seedTodo('Second', dueAt: DateTime(2026, 12, 22, 13));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Second'), findsOneWidget);

    await disposeApp(tester);
  });
}

class _TestSchedulingService extends SchedulingService {
  _TestSchedulingService(AppDatabase database)
    : super(
        events: database.scheduleEventDao,
        reminders: database.reminderDao,
        todos: database.todoItemDao,
      );
}

class _FailingTodoService extends _TestSchedulingService {
  _FailingTodoService(super.database);

  @override
  Future<TodoItem> createTodo({
    required String title,
    String? details,
    DateTime? dueAt,
    String? listId,
  }) {
    throw StateError('raw write failure');
  }
}

class _VanishingTodoService extends _TestSchedulingService {
  _VanishingTodoService(super.database);

  @override
  Future<TodoItem?> getTodo(String id) async => null;
}

class _UnreadableTodoService extends _TestSchedulingService {
  _UnreadableTodoService(super.database);

  @override
  Future<TodoItem?> getTodo(String id) async {
    throw StateError('raw read failure');
  }
}

class _FailingDeleteService extends _TestSchedulingService {
  _FailingDeleteService(super.database);

  @override
  Future<void> deleteTodo(String id) async {
    throw StateError('raw delete failure');
  }
}

class _FailingCompleteService extends _TestSchedulingService {
  _FailingCompleteService(super.database);

  @override
  Future<TodoItem> completeTodo(String id) async {
    throw StateError('raw complete failure');
  }
}

class _UnreadableEventService extends _TestSchedulingService {
  _UnreadableEventService(super.database);

  @override
  Future<ScheduleEvent?> getEvent(String id) async {
    throw StateError('raw event read failure');
  }
}
