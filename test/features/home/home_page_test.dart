import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:latentspace/features/home/providers/home_clock_provider.dart';
import 'package:latentspace/features/home/providers/home_providers.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/settings/controllers/currency_controller.dart';
import 'package:latentspace/features/todos/pages/todos_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SchedulingService scheduling;
  late FinanceService finance;
  late NotesService notes;
  late DateTime now;

  setUpAll(tzdata.initializeTimeZones);

  setUp(() {
    now = DateTime(2026, 5, 6, 10);
    database = createTestDatabase();
    scheduling = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
    finance = FinanceService(
      categories: database.financeCategoryDao,
      transactions: database.financeTransactionDao,
      budgets: database.financeBudgetDao,
      clock: () => now,
    );
    notes = NotesService(database.notesDao, clock: () => now);
  });

  tearDown(() => database.close());

  Future<void> pump(
    WidgetTester tester, {
    List<Override> overrides = const [],
    double width = 420,
    double textScale = 1,
  }) async {
    // Tall enough for the whole page, so nothing is half out of view.
    tester.view.physicalSize = Size(width, 5000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...readyAppOverrides(database),
          schedulingServiceProvider.overrideWithValue(scheduling),
          financeServiceProvider.overrideWithValue(finance),
          notesServiceProvider.overrideWithValue(notes),
          homeClockProvider.overrideWithValue(() => now),
          plannerClockProvider.overrideWithValue(() => now),
          financeClockProvider.overrideWithValue(() => now),
          ...overrides,
        ],
        child: const LatentSpaceApp(),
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

  Finder within(String key, Finder finder) =>
      find.descendant(of: find.byKey(ValueKey(key)), matching: finder);

  Future<Reminder> missedReminder() async {
    final reminder = await scheduling.createReminder(
      title: 'Take medicine',
      triggerAt: now.add(const Duration(hours: 1)),
    );
    now = now.add(const Duration(hours: 2));
    return reminder;
  }

  testWidgets('a new user sees what each part is for', (tester) async {
    await pump(tester);

    expect(find.text('Good morning.'), findsOneWidget);
    expect(find.text('Getting started'), findsOneWidget);
    expect(find.text('Needs attention'), findsNothing);
    expect(find.text('Nothing more today.'), findsOneWidget);
    expect(find.text('No open to-dos.'), findsOneWidget);
    expect(within('home-finances', find.text(r'$0.00')), findsNWidgets(2));
    expect(find.text('Your notes appear here.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('an overdue to-do can be completed, and that undone', (
    tester,
  ) async {
    final todo = await scheduling.createTodo(
      title: 'Return the books',
      dueAt: DateTime(2026, 5, 5, 9),
    );
    await pump(tester);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.byKey(const ValueKey('attention-card')), findsOneWidget);

    await tap(
      tester,
      within(
        'attention-todo:${todo.id}',
        find.byTooltip('Mark "Return the books" done'),
      ),
    );
    expect((await scheduling.listOpenTodos()), isEmpty);
    expect(find.text('Needs attention'), findsNothing);

    await tap(tester, find.text('Undo'));
    expect((await scheduling.listOpenTodos()).single.id, todo.id);
    expect(find.text('Needs attention'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a missed reminder can be cleared, and that undone', (
    tester,
  ) async {
    final reminder = await missedReminder();
    await pump(
      tester,
      overrides: [
        plannerAgendaProvider.overrideWith((ref) async {
          ref.watch(plannerClockProvider);
          return PlannerAgendaData(
            upcoming: const [],
            overdueTodos: const [],
            laterTodos: const [],
            undatedTodos: const [],
            missedReminders: await scheduling.getMissedReminders(now: now),
          );
        }),
      ],
    );
    expect(find.textContaining('Missed'), findsOneWidget);

    await tap(tester, find.byTooltip('Mark "Take medicine" done'));
    expect(await scheduling.getReminder(reminder.id), isNull);
    expect(find.text('Reminder cleared.'), findsOneWidget);

    await tap(tester, find.text('Undo'));
    expect(await scheduling.getReminder(reminder.id), isNotNull);
    await close(tester);
  });

  testWidgets('a long list is short at first', (tester) async {
    for (var i = 1; i <= 7; i++) {
      await scheduling.createTodo(
        title: 'Late $i',
        dueAt: DateTime(2026, 5, i <= 5 ? i : 5, i),
      );
    }
    await pump(tester);
    final rows = find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey<String>(:final value) => value.startsWith('attention-todo:'),
        _ => false,
      },
    );
    expect(rows, findsNWidgets(5));
    expect(within('home-todos', find.text('And 3 more')), findsOneWidget);

    await tap(tester, find.text('Show all 7'));
    expect(rows, findsNWidgets(7));
    await close(tester);
  });

  testWidgets('Today shows only what is still to come', (tester) async {
    Future<void> event(String title, int hour) => scheduling.createEvent(
      title: title,
      startAt: DateTime(2026, 5, 6, hour),
      endAt: DateTime(2026, 5, 6, hour + 1),
    );
    await event('Breakfast', 7);
    await event('Dentist', 15);
    await event('Lunch', 12);
    await scheduling.createEvent(
      title: 'Holiday',
      startAt: DateTime(2026, 5, 6),
      endAt: DateTime(2026, 5, 6),
      allDay: true,
    );
    await scheduling.createEvent(
      title: 'Tomorrow',
      startAt: DateTime(2026, 5, 7, 9),
      endAt: DateTime(2026, 5, 7, 10),
    );
    await pump(tester);

    Finder row(String title) => within('home-today', find.text(title));
    expect(row('Breakfast'), findsNothing);
    expect(row('Tomorrow'), findsNothing);
    double top(String title) => tester.getTopLeft(row(title)).dy;
    expect(top('Lunch'), lessThan(top('Dentist')));
    expect(top('Dentist'), lessThan(top('Holiday')));

    // Coming back to the app later in the day.
    now = DateTime(2026, 5, 6, 14);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(row('Lunch'), findsNothing);
    expect(find.text('Good afternoon.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a to-do is completed from its card', (tester) async {
    final todo = await scheduling.createTodo(title: 'Buy stamps');
    await pump(tester);

    await tap(tester, find.byKey(ValueKey('home-todo-check-${todo.id}')));
    expect(await scheduling.listOpenTodos(), isEmpty);
    expect(within('home-todos', find.text('All done.')), findsOneWidget);

    await tap(tester, find.text('Undo'));
    expect(within('home-todos', find.text('Buy stamps')), findsOneWidget);

    await tap(tester, within('home-todos', find.text('See all')));
    expect(find.byType(TodosPage), findsOneWidget);
    await close(tester);
  });

  testWidgets('finances never leave out a currency silently', (tester) async {
    final category = await finance.createCategory(
      name: 'Food out',
      kind: 'expense',
    );
    for (final (amount, currency) in [(4000, 'EUR'), (2500, 'USD')]) {
      await finance.createTransaction(
        kind: 'expense',
        amountMinor: amount,
        currency: currency,
        categoryId: category.id,
        occurredAt: now,
      );
    }
    await finance.createBudget(
      categoryId: category.id,
      amountMinor: 10000,
      currency: 'EUR',
    );
    await pump(
      tester,
      overrides: [exchangeRatesProvider.overrideWith((ref) async => null)],
    );

    expect(within('home-finances', find.text(r'$25.00')), findsOneWidget);
    expect(
      within(
        'home-finances',
        find.textContaining('Amounts in EUR are not included'),
      ),
      findsOneWidget,
    );
    expect(within('home-finances', find.text('Details')), findsOneWidget);
    await close(tester);
  });

  testWidgets('notes keep a pinned one, show the newest first, and open', (
    tester,
  ) async {
    final pinned = await notes.createNote(title: 'Pinned', content: 'a');
    await notes.updateNote(pinned.id, isPinned: true);
    now = now.add(const Duration(minutes: 1));
    for (final title in ['One', 'Two', 'Three']) {
      await notes.createNote(title: title, content: 'b');
    }
    await pump(tester);

    final cards = find.byWidgetPredicate(
      (widget) => switch (widget.key) {
        ValueKey<String>(:final value) => value.startsWith('home-note-'),
        _ => false,
      },
    );
    expect(cards, findsNWidgets(3));
    expect(tester.widget(cards.last).key, ValueKey('home-note-${pinned.id}'));

    await tap(tester, cards.first);
    expect(find.byType(NoteEditorPage), findsOneWidget);
    await close(tester);
  });

  testWidgets('quick add pills and recent tasks are removed from Home', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('home-add-event')), findsNothing);
    expect(find.byKey(const ValueKey('home-add-todo')), findsNothing);
    expect(find.byKey(const ValueKey('home-add-note')), findsNothing);
    expect(find.byKey(const ValueKey('home-add-expense')), findsNothing);
    expect(find.text('Recent tasks'), findsNothing);
    expect(find.text('View all history'), findsNothing);
    await close(tester);
  });

  testWidgets('attention includes starting-soon events and due bills', (
    tester,
  ) async {
    await scheduling.createEvent(
      title: 'Team standup',
      startAt: now.add(const Duration(minutes: 30)),
      endAt: now.add(const Duration(hours: 1)),
    );
    await pump(
      tester,
      overrides: [
        homeAttentionBillsProvider.overrideWith(
          (_) async => [
            FinanceBill(
              id: 'bill-1',
              name: 'Internet',
              amountMinor: 150000,
              currency: 'PHP',
              frequency: 'monthly',
              firstDueOn: DateTime.utc(2026, 4, 6),
              nextDueOn: DateTime.utc(2026, 5, 6),
              showOnCalendar: true,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        ),
      ],
    );

    expect(within('attention-card', find.text('Team standup')), findsOneWidget);
    expect(find.textContaining('Starting soon'), findsOneWidget);
    expect(find.byKey(const ValueKey('attention-bill:bill-1')), findsOneWidget);
    expect(find.textContaining('Bill due today'), findsOneWidget);
    await close(tester);
  });

  testWidgets('one part that fails leaves the others, and can be retried', (
    tester,
  ) async {
    var fails = true;
    await notes.createNote(title: 'Still here', content: 'a');
    await pump(
      tester,
      overrides: [
        homeFinanceProvider.overrideWith((ref) async {
          if (fails) throw StateError('secret detail');
          return const [];
        }),
      ],
    );
    expect(
      find.text('Your finances could not be loaded. Nothing was changed.'),
      findsOneWidget,
    );
    expect(find.textContaining('secret'), findsNothing);
    expect(find.text('Still here'), findsOneWidget);

    fails = false;
    await tap(tester, find.text('Try again'));
    expect(within('home-finances', find.text('Spent')), findsOneWidget);
    await close(tester);
  });

  testWidgets('everything fits with large text, with full touch targets', (
    tester,
  ) async {
    await scheduling.createTodo(
      title: 'A to-do with quite a long title that needs two lines',
      dueAt: DateTime(2026, 5, 5, 9),
    );
    await scheduling.createEvent(
      title: 'An event with quite a long title that needs two lines',
      location: 'A place with a long name',
      startAt: DateTime(2026, 5, 6, 15),
      endAt: DateTime(2026, 5, 6, 16),
    );
    await finance.createTransaction(
      kind: 'expense',
      amountMinor: 123456789,
      currency: 'EUR',
      occurredAt: now,
    );
    await notes.createNote(title: 'A note', content: 'a');
    final handle = tester.ensureSemantics();
    for (final width in [320.0, 420.0, 700.0, 1100.0]) {
      for (final scale in [1.0, 2.0]) {
        await pump(tester, width: width, textScale: scale);
        expect(tester.takeException(), isNull, reason: '$width at $scale');
        expect(find.byType(HomePage), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await close(tester);
      }
    }
    handle.dispose();
  });
}
