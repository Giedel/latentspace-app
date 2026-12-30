import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/todos/pages/todos_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

/// The to-dos as a page on a phone and as a dialog on a large window, in light
/// and dark.
///
/// After an intended change, run this file with `--update-goldens` and look at
/// every image before committing it.
void main() {
  for (final (name, size) in [
    ('phone', const Size(420, 900)),
    ('desktop', const Size(1200, 900)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('to-dos, $name, ${brightness.name}', (tester) async {
        await tester.runAsync(loadGoldenFonts);
        useGoldenSurface(tester, size);
        final database = createTestDatabase();
        addTearDown(database.close);
        await seedSampleData(database);
        final service = SchedulingService(
          events: database.scheduleEventDao,
          reminders: database.reminderDao,
          todos: database.todoItemDao,
          clock: () => sampleNow,
        );
        final list = await service.createList('Home');
        await service.createList('Lisbon');
        await service.createTodo(
          title: 'Return the library books',
          dueAt: sampleNow.subtract(const Duration(days: 1)),
          listId: list.id,
        );
        final done = await service.createTodo(title: 'Renew the passport');
        await service.completeTodo(done.id);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(database),
              plannerClockProvider.overrideWithValue(() => sampleNow),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: brightness == Brightness.light
                  ? AppTheme.lightTheme
                  : AppTheme.darkTheme,
              home: const Scaffold(body: LibraryPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('library-open-todos')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('todos-completed')));
        await tester.pumpAndSettle();
        expect(find.byType(TodosPage), findsOneWidget);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('images/todos_${name}_${brightness.name}.png'),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      });
    }
  }
}
