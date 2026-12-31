import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/scheduling/scheduling_service.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_database.dart';

const _success = 'HapticFeedbackType.lightImpact';
const _deleted = 'HapticFeedbackType.mediumImpact';

void main() {
  late AppDatabase database;
  late List<Object?> felt;
  final now = DateTime(2026, 12, 22, 10);

  setUp(() {
    database = createTestDatabase();
    felt = [];
  });
  tearDown(() => database.close());

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(520, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          plannerClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(home: Scaffold(body: page)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<TodoItem> seedTodo() => SchedulingService(
    events: database.scheduleEventDao,
    reminders: database.reminderDao,
    todos: database.todoItemDao,
  ).createTodo(title: 'Buy milk', dueAt: now);

  testWidgets('completing a to-do and undoing it', (tester) async {
    final todo = await seedTodo();
    await pump(tester, const PlannerPage());

    await tap(
      tester,
      find.byKey(ValueKey('calendar-complete-todo:${todo.id}')),
    );
    expect(felt, [_success]);

    await tap(tester, find.text('Undo'));
    expect(felt, [_success, _success]);
    await close(tester);
  });

  testWidgets('deleting a planner item, but not cancelling', (tester) async {
    final todo = await seedTodo();
    await pump(tester, const PlannerPage());

    await tap(tester, find.byKey(ValueKey('calendar-lane-todo:${todo.id}')));
    for (final (answer, expected) in [
      ('cancel', <String>[]),
      ('confirm', [_deleted]),
    ]) {
      await tap(tester, find.byKey(const ValueKey('planner-form-delete')));
      await tap(tester, find.byKey(ValueKey('planner-delete-$answer')));
      expect(felt, expected);
    }
    await close(tester);
  });

  testWidgets('deleting a note', (tester) async {
    final note = await NotesService(database.notesDao)
        .createNote(title: 'Old', content: 'Text');
    await pump(tester, NoteEditorPage(noteId: note.id));

    await tap(tester, find.byTooltip('Delete note'));
    await tap(tester, find.byKey(const ValueKey('note-delete-confirm')));

    expect(felt, [_deleted]);
    await close(tester);
  });

  testWidgets('saving a transaction', (tester) async {
    await pump(tester, const FinancesPage());

    await tap(tester, find.byKey(const ValueKey('finances-add-fab')));
    await tap(tester, find.byKey(const ValueKey('finances-add-transaction')));
    await tester.enterText(
      find.byKey(const ValueKey('finance-amount-field')),
      '12.50',
    );
    await tap(tester, find.byKey(const ValueKey('finance-save')));

    expect(felt, [_success]);
    await close(tester);
  });
}
