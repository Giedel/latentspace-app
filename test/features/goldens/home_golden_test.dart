import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:latentspace/features/home/providers/home_clock_provider.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/settings/controllers/currency_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import '../../helpers/golden_app.dart';
import '../../helpers/ready_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

/// The whole Home page on a phone and in a large window, in light and dark.
///
/// After an intended change, run this file with `--update-goldens` and look at
/// every image before committing it.
void main() {
  setUpAll(tzdata.initializeTimeZones);

  for (final (name, size) in [
    ('phone', const Size(420, 1750)),
    ('desktop', const Size(900, 1350)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('home, $name, ${brightness.name}', (tester) async {
        await tester.runAsync(loadGoldenFonts);
        useGoldenSurface(tester, size);
        final database = createTestDatabase();
        addTearDown(database.close);
        await seedSampleData(database);
        final scheduling = SchedulingService(
          events: database.scheduleEventDao,
          reminders: database.reminderDao,
          todos: database.todoItemDao,
          clock: () => sampleNow,
        );
        final finance = FinanceService(
          categories: database.financeCategoryDao,
          transactions: database.financeTransactionDao,
          budgets: database.financeBudgetDao,
          clock: () => sampleNow,
        );
        final notes = NotesService(database.notesDao, clock: () => sampleNow);
        await scheduling.createTodo(
          title: 'Return the library books',
          dueAt: sampleNow.subtract(const Duration(days: 1)),
        );
        await scheduling.createEvent(
          title: 'Team offsite',
          startAt: sampleNow,
          endAt: sampleNow,
          allDay: true,
        );
        await notes.updateNote(
          (await notes.listActiveNotes()).last.id,
          isPinned: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              // The currency of the sample data.
              defaultCurrencyProvider.overrideWith(
                () => CurrencyController(initial: 'EUR'),
              ),
              ...readyAppOverrides(database),
              schedulingServiceProvider.overrideWithValue(scheduling),
              financeServiceProvider.overrideWithValue(finance),
              homeClockProvider.overrideWithValue(() => sampleNow),
              plannerClockProvider.overrideWithValue(() => sampleNow),
              financeClockProvider.overrideWithValue(() => sampleNow),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: brightness == Brightness.light
                  ? AppTheme.lightTheme
                  : AppTheme.darkTheme,
              home: const Scaffold(body: HomePage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('images/home_full_${name}_${brightness.name}.png'),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      });
    }
  }
}
