import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/core/trash/trash_models.dart';
import 'package:latentspace/features/library/providers/library_providers.dart';
import 'package:latentspace/features/trash/pages/trash_page.dart';
import 'package:latentspace/features/trash/providers/trash_providers.dart';
import 'package:latentspace/features/trash/utils/trash_display.dart';
import 'package:latentspace/shared/widgets/app_skeleton.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;

  setUp(() => database = createTestDatabase());
  tearDown(() => database.close());

  Future<void> pump(
    WidgetTester tester, {
    List<Override> overrides = const [],
    Size size = const Size(420, 900),
    double textScale = 1,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          ...overrides,
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const TrashPage(),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<Note> deleteNote(String title) async {
    final notes = NotesService(database.notesDao);
    final note = await notes.createNote(title: title, content: '');
    await notes.softDeleteNote(note.id);
    return note;
  }

  Future<void> deleteTodo(String title) async {
    final scheduling = SchedulingService(
      events: database.scheduleEventDao,
      reminders: database.reminderDao,
      todos: database.todoItemDao,
    );
    await scheduling.deleteTodo((await scheduling.createTodo(title: title)).id);
  }

  testWidgets('shows a skeleton while loading', (tester) async {
    await pump(
      tester,
      settle: false,
      overrides: [
        trashContentsProvider.overrideWith((ref) => Completer<Never>().future),
      ],
    );
    expect(find.byType(AppSkeleton), findsOneWidget);
    await close(tester);
  });

  testWidgets('explains a failure and tries again', (tester) async {
    var loads = 0;
    await pump(
      tester,
      overrides: [
        trashContentsProvider.overrideWith(
          (ref) async => loads++ == 0
              ? throw StateError('raw failure')
              : const TrashContents(items: []),
        ),
      ],
    );
    expect(find.text('The trash is unavailable'), findsOneWidget);
    expect(find.textContaining('raw failure'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('The trash is empty'), findsOneWidget);
    await close(tester);
  });

  testWidgets('says when some items could not be loaded', (tester) async {
    await deleteTodo('Water plants');
    await database.customStatement('DROP TABLE notes');
    await pump(tester);

    expect(find.text('Water plants'), findsOneWidget);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await close(tester);
  });

  testWidgets('filters by kind', (tester) async {
    await deleteNote('Old idea');
    await deleteTodo('Water plants');
    await pump(tester);
    expect(find.text('Old idea'), findsOneWidget);
    expect(find.byKey(const ValueKey('trash-filter-budget')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('trash-filter-todo')));
    await tester.pumpAndSettle();

    expect(find.text('Water plants'), findsOneWidget);
    expect(find.text('Old idea'), findsNothing);
    await close(tester);
  });

  testWidgets('restores an item and refreshes its own screen', (tester) async {
    final note = await deleteNote('Old idea');
    await pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TrashPage)),
    );
    final active = container.listen(activeNotesProvider, (_, _) {});
    await tester.pumpAndSettle();
    expect(active.read().value, isEmpty);

    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey('trash-note-${note.id}')),
        matching: find.byTooltip('Restore Old idea'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Note restored'), findsOneWidget);
    expect(find.text('The trash is empty'), findsOneWidget);
    expect(active.read().value!.single.title, 'Old idea');
    active.close();
    await close(tester);
  });

  testWidgets('erases only after a confirmation', (tester) async {
    final note = await deleteNote('Old idea');
    await pump(tester);
    final erase = find.byTooltip('Delete Old idea forever');

    await tester.tap(erase);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trash-erase-cancel')));
    await tester.pumpAndSettle();
    expect(await database.notesDao.findById(note.id), isNotNull);

    await tester.tap(erase);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('trash-erase-confirm')));
    await tester.pumpAndSettle();

    expect(await database.notesDao.findById(note.id), isNull);
    expect(find.text('Note erased'), findsOneWidget);
    await close(tester);
  });

  testWidgets('fits large text and every width', (tester) async {
    await deleteNote('A fairly long title that needs more than one line here');
    await deleteTodo('Water plants');
    for (final width in [420.0, 700.0, 1100.0]) {
      await pump(tester, size: Size(width, 900), textScale: 2);
      expect(tester.takeException(), isNull);
    }
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await close(tester);
  });

  test('time left is rounded down to whole days', () {
    final now = DateTime(2026, 12, 29);
    String label(Duration left) => trashTimeLeftLabel(now.add(left), now: now);

    expect(label(const Duration(days: 30)), 'Erased in 30 days');
    expect(label(const Duration(days: 1, hours: 5)), 'Erased in 1 day');
    expect(label(const Duration(hours: 5)), 'Erased soon');
  });
}
