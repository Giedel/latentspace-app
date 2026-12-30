import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/scheduling/event_details.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/calendar_providers.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

/// The Calendar page with a full day and month, in light and dark.
///
/// After an intended change, run this file with `--update-goldens` and look at
/// every image before committing it.
void main() {
  Future<void> seed(SchedulingService scheduling) async {
    final day = DateTime(sampleNow.year, sampleNow.month, sampleNow.day);
    DateTime at(int days, int hour, [int minute = 0]) =>
        DateTime(day.year, day.month, day.day + days, hour, minute);
    Future<void> event(
      String title,
      DateTime start,
      int minutes, {
      EventColor? color,
      String? location,
      String? recurrenceRule,
    }) => scheduling.createEvent(
      title: title,
      startAt: start,
      endAt: start.add(Duration(minutes: minutes)),
      color: color,
      location: location,
      recurrenceRule: recurrenceRule,
    );
    Future<void> days(String title, int first, int last, EventColor color) =>
        scheduling.createEvent(
          title: title,
          startAt: at(first, 0),
          endAt: at(last, 0),
          allDay: true,
          color: color,
        );

    await days('Design conference', -1, 1, EventColor.blue);
    await days('Family visit', 9, 13, EventColor.rose);
    await event(
      'Stand-up',
      at(-7, 9),
      15,
      color: EventColor.teal,
      recurrenceRule: 'FREQ=WEEKLY',
    );
    await event('Project review', at(0, 10), 90, location: 'Room 2');
    await event('Call with Sam', at(0, 10, 30), 45, color: EventColor.amber);
    await event('Dentist', at(0, 15), 60, color: EventColor.rose);
    await event('Yoga', at(2, 18), 60, color: EventColor.teal);
    await event('Lunch', at(2, 12), 60, color: EventColor.amber);
    await event('Release planning', at(2, 9), 60);
    await scheduling.createTodo(title: 'Send the invoice', dueAt: at(0, 17));
  }

  for (final brightness in Brightness.values) {
    for (final (device, size) in [
      ('phone', const Size(420, 900)),
      ('tablet', const Size(1100, 800)),
    ]) {
      testWidgets('calendar on a $device, ${brightness.name}', (tester) async {
        await tester.runAsync(loadGoldenFonts);
        useGoldenSurface(tester, size);
        final database = createTestDatabase();
        addTearDown(database.close);
        final scheduling = SchedulingService(
          events: database.scheduleEventDao,
          reminders: database.reminderDao,
          todos: database.todoItemDao,
          clock: () => sampleNow,
        );
        await seed(scheduling);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(database),
            plannerClockProvider.overrideWithValue(() => sampleNow),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: brightness == Brightness.light
                  ? AppTheme.lightTheme
                  : AppTheme.darkTheme,
              home: const Scaffold(body: SafeArea(child: PlannerPage())),
            ),
          ),
        );
        for (final view in CalendarView.values) {
          container.read(calendarSelectionProvider.notifier).show(view);
          await tester.pumpAndSettle();
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'images/calendar_${view.name}_${device}_${brightness.name}.png',
            ),
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      });
    }
  }
}
