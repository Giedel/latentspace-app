import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/scheduling/event_details.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/calendar_providers.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/shell/controllers/shell_navigation_controller.dart';
import 'package:latentspace/features/shell/models/shell_destination.dart';
import 'package:latentspace/features/shell/pages/app_shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late SchedulingService scheduling;
  late ProviderContainer container;
  final now = DateTime(2026, 12, 22, 10);

  setUpAll(tzdata.initializeTimeZones);

  setUp(() {
    database = createTestDatabase();
    scheduling = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
      clock: () => now,
    );
  });

  tearDown(() => database.close());

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(420, 900),
    double textScale = 1,
    Brightness brightness = Brightness.light,
    List<Override> overrides = const [],
    Widget home = const Scaffold(body: PlannerPage()),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        plannerClockProvider.overrideWithValue(() => now),
        schedulingServiceProvider.overrideWithValue(scheduling),
        ...overrides,
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              alwaysUse24HourFormat: true,
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Bringing a day of the week strip into view would swipe to another week.
  Future<void> tapDay(WidgetTester tester, int day) async {
    await tester.tap(key('calendar-day-12-$day'));
    await tester.pumpAndSettle();
  }

  /// Marks an hour, and opens the form from the block that appears there.
  Future<void> createAtHour(WidgetTester tester, int hour) async {
    await tap(tester, key('calendar-hour-$hour'));
    await tap(tester, find.textContaining('New event · $hour:00'));
  }

  /// Unmounts the page, so its database streams end before the test does.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<ScheduleEvent> event(
    String title,
    DateTime start, {
    Duration length = const Duration(hours: 1),
    EventColor? color,
    String? location,
  }) => scheduling.createEvent(
    title: title,
    startAt: start,
    endAt: start.add(length),
    color: color,
    location: location,
  );

  Future<ScheduleEvent> trip() => scheduling.createEvent(
    title: 'Trip',
    startAt: DateTime(2026, 12, 21),
    endAt: DateTime(2026, 12, 23),
    allDay: true,
  );

  testWidgets('an open day says so and shows the current time', (tester) async {
    await pump(tester);

    expect(find.textContaining('nothing planned'), findsOneWidget);
    expect(key('calendar-now'), findsOneWidget);
    await close(tester);
  });

  testWidgets('shows events among the hours and whole days above them', (
    tester,
  ) async {
    await event('Standup', DateTime(2026, 12, 22, 9), location: 'Room 2');
    await event('Review', DateTime(2026, 12, 22, 13));
    await trip();
    await scheduling.createTodo(
      title: 'Pack bags',
      dueAt: DateTime(2026, 12, 22, 18),
    );
    await pump(tester);

    expect(find.text('09:00 – 10:00 · Room 2'), findsOneWidget);
    expect(find.text('3h free'), findsOneWidget);
    expect(find.text('Day 2 of 3'), findsOneWidget);
    expect(find.text('Pack bags'), findsOneWidget);

    await tap(tester, key('calendar-show-todos'));
    expect(find.text('Pack bags'), findsNothing);
    await close(tester);
  });

  testWidgets('completes a due to-do in place and offers undo', (tester) async {
    final todo = await scheduling.createTodo(
      title: 'Pack bags',
      dueAt: DateTime(2026, 12, 22, 18),
    );
    await pump(tester);

    await tap(tester, find.byType(Checkbox));
    expect(find.text('"Pack bags" marked done.'), findsOneWidget);
    expect((await scheduling.getTodo(todo.id))?.completedAt, isNotNull);
    await close(tester);
  });

  testWidgets('moves through days and weeks and back to today', (tester) async {
    await event('Dentist', DateTime(2026, 12, 24, 8));
    await event('Later', DateTime(2026, 12, 29, 8));
    // The button for today is in the header of the app.
    await pump(
      tester,
      overrides: readyAppOverrides(database).skip(1).toList(),
      home: const AppShell(),
    );
    await tap(tester, key('nav-calendar'));
    expect(key('calendar-today'), findsNothing);

    await tapDay(tester, 24);
    expect(find.text('Dentist'), findsOneWidget);
    expect(key('calendar-now'), findsNothing);

    await tapDay(tester, 22);
    await tap(tester, key('calendar-next'));
    expect(find.text('Later'), findsOneWidget);

    expect(
      tester.getSize(key('calendar-today')).height,
      greaterThanOrEqualTo(48),
    );
    await tap(tester, key('calendar-today'));
    expect(find.text('Later'), findsNothing);
    expect(key('calendar-now'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the month opens the hours of a tapped day', (tester) async {
    await event('Dentist', DateTime(2026, 12, 24, 8));
    await trip();
    await pump(tester);

    await tap(tester, key('calendar-view-month'));
    expect(find.text('Trip'), findsOneWidget);
    await tap(tester, key('calendar-month-day-12-24'));

    expect(
      container.read(calendarSelectionProvider).view,
      CalendarView.timeline,
    );
    expect(key('calendar-hour-8'), findsOneWidget);
    expect(find.text('Dentist'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a tapped hour starts an event there with all its details', (
    tester,
  ) async {
    await pump(tester);
    await createAtHour(tester, 14);
    await tester.enterText(key('planner-title-field'), 'Lunch');
    await tester.enterText(key('planner-location-field'), 'Cafe');
    await tap(tester, key('planner-color-teal'));
    await tap(tester, key('planner-save'));

    final saved = (await scheduling.listActiveEvents()).single;
    expect(saved.startAt.toLocal(), DateTime(2026, 12, 22, 14));
    expect(saved.endAt.toLocal(), DateTime(2026, 12, 22, 15));
    expect(saved.location, 'Cafe');
    expect(saved.color, 'teal');
    expect(find.text('Lunch'), findsOneWidget);
    await close(tester);
  });

  testWidgets('saves a whole-day event with a reminder', (tester) async {
    await pump(tester);
    await tapDay(tester, 24);
    await tap(tester, key('planner-add'));
    await tap(tester, key('planner-add-event'));
    await tester.enterText(key('planner-title-field'), 'Holiday');
    await tap(tester, key('planner-all-day'));
    expect(find.text('Last day'), findsOneWidget);
    await tap(tester, find.text('No reminder'));
    await tap(tester, find.text('1 day before').last);
    await tap(tester, key('planner-save'));

    final saved = (await scheduling.listActiveEvents()).single;
    expect(saved.allDay, isTrue);
    expect(saved.startAt, DateTime.utc(2026, 12, 24));
    expect(saved.endAt, DateTime.utc(2026, 12, 25));
    expect(
      await scheduling.eventReminderLead(saved.id),
      const Duration(days: 1),
    );
    await close(tester);
  });

  testWidgets('a reminder in the past is explained and saves nothing', (
    tester,
  ) async {
    await pump(tester);
    await createAtHour(tester, 11);
    await tester.enterText(key('planner-title-field'), 'Soon');
    await tap(tester, find.text('No reminder'));
    await tap(tester, find.text('1 day before').last);
    await tap(tester, key('planner-save'));

    expect(find.textContaining('has already passed'), findsOneWidget);
    expect(await scheduling.listActiveEvents(), isEmpty);
    await close(tester);
  });

  testWidgets('editing keeps details and deletes after a question', (
    tester,
  ) async {
    final saved = await event(
      'Standup',
      DateTime(2026, 12, 22, 12),
      color: EventColor.rose,
      location: 'Room 2',
    );
    await pump(tester);
    await tap(tester, find.text('Standup'));
    await tester.enterText(key('planner-title-field'), 'Daily');
    await tap(tester, key('planner-save'));

    final edited = await scheduling.getEvent(saved.id);
    expect(edited?.title, 'Daily');
    expect(edited?.color, 'rose');
    expect(edited?.location, 'Room 2');

    await tap(tester, find.text('Daily'));
    await tap(tester, key('planner-form-delete'));
    await tap(tester, key('planner-delete-confirm'));
    expect(await scheduling.getEvent(saved.id), isNull);
    expect(key('planner-title-field'), findsNothing);
    await close(tester);
  });

  testWidgets('a bill on the calendar leads to Finances', (tester) async {
    await pump(tester);
    await container
        .read(financeServiceProvider)
        .createBill(
          name: 'Rent',
          amountMinor: 90000,
          currency: 'EUR',
          frequency: BillFrequency.monthly,
          dueOn: DateTime(2026, 12, 22),
          showOnCalendar: true,
        );
    await tester.pumpAndSettle();

    await tap(tester, find.text('Rent'));
    expect(
      container.read(shellNavigationControllerProvider),
      ShellDestination.finances,
    );
    await close(tester);
  });

  testWidgets('a failure is explained and can be retried', (tester) async {
    var fails = true;
    await pump(
      tester,
      overrides: [
        calendarDataProvider.overrideWith((ref) {
          if (fails) throw StateError('secret detail');
          return CalendarData(
            const [],
            range: ref.watch(calendarSelectionProvider).range,
          );
        }),
      ],
    );
    expect(find.text('Your calendar could not be loaded'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);

    fails = false;
    await tap(tester, find.text('Try again'));
    expect(find.textContaining('nothing planned'), findsOneWidget);
    await close(tester);
  });

  for (final width in [420.0, 700.0, 1100.0]) {
    for (final view in CalendarView.values) {
      testWidgets('${view.name} fits $width at 200% text', (tester) async {
        await event('A rather long name', DateTime(2026, 12, 22, 9));
        await event('Overlap', DateTime(2026, 12, 22, 9, 15));
        await event('Third', DateTime(2026, 12, 22, 9, 30));
        await trip();
        await pump(
          tester,
          size: Size(width, 900),
          textScale: 2,
          brightness: Brightness.dark,
        );
        container.read(calendarSelectionProvider.notifier).show(view);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }
  }
}
