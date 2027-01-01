import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/navigation/app_navigation_gateway.dart';
import 'package:latentspace/core/reversal/recovery_assessment.dart';
import 'package:latentspace/core/reversal/reversal_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/history/providers/history_providers.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/library/widgets/note_tile.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/planner/widgets/calendar_reminder_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_database.dart';
import 'planner/agenda_view_override.dart';

class _FakeRecovery implements TaskRecoveryService {
  String? recovered;

  @override
  Future<ReversalSummary> recoverTaskActions({
    required String taskId,
    String? conversationId,
  }) async {
    recovered = taskId;
    return const ReversalSummary(reversed: 1);
  }
}

void main() {
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() => database = createTestDatabase());
  tearDown(() => database.close());

  void resize(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester,
    Widget page,
    double width, {
    List<Override> overrides = const [],
    Future<void> Function()? seed,
  }) async {
    resize(tester, width);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        ...overrides,
      ],
    );
    await seed?.call();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          navigatorObservers: [
            container.read(appNavigationGatewayProvider).observer,
          ],
          home: Scaffold(body: page),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 10));
  }

  final title = find.byKey(const ValueKey('note-title-field'));
  final save = find.byKey(const ValueKey('note-save'));

  group('Library beside the editor', () {
    Future<void> pumpLibrary(WidgetTester tester) => pump(
      tester,
      const LibraryPage(),
      1100,
      seed: () async {
        final notes = container.read(notesServiceProvider);
        await notes.createNote(title: 'Groceries', content: 'Milk');
        await notes.createNote(title: 'Books', content: 'Dune');
      },
    );

    testWidgets('selecting shows the note and marks it in the list', (
      tester,
    ) async {
      await pumpLibrary(tester);
      expect(find.text('Select a note'), findsOneWidget);

      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Books'));
      await tester.pumpAndSettle();

      expect(find.byType(NoteTile), findsNWidgets(2));
      expect(tester.widget<TextField>(title).controller!.text, 'Books');
      final selected = tester
          .widgetList<NoteTile>(find.byType(NoteTile))
          .where((tile) => tile.selected);
      expect(selected.single.note.title, 'Books');
      await close(tester);
    });

    testWidgets('a saved note stays open, new or old', (tester) async {
      await pumpLibrary(tester);

      await tester.tap(find.byKey(const ValueKey('library-add-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-new-note')));
      await tester.pumpAndSettle();
      await tester.enterText(title, 'Trip');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(title).controller!.text, 'Trip');
      expect(find.byType(NoteTile), findsNWidgets(3));

      await tester.enterText(title, 'Trip to Rome');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(title).controller!.text, 'Trip to Rome');

      // Nothing is unsaved any more, so switching does not ask.
      await tester.tap(find.text('Books'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Trip to Rome'), findsOneWidget);
      await close(tester);
    });

    testWidgets('deleting the open note clears the pane', (tester) async {
      await pumpLibrary(tester);
      await tester.tap(find.text('Books'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('note-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('note-delete-confirm')));
      await tester.pumpAndSettle();

      expect(find.text('Select a note'), findsOneWidget);
      expect(find.byType(NoteTile), findsOneWidget);
      await close(tester);
    });

    testWidgets('switching asks before dropping typed text', (tester) async {
      await pumpLibrary(tester);
      await tester.tap(find.text('Books'));
      await tester.pumpAndSettle();
      await tester.enterText(title, 'Unsaved');
      await tester.pump();

      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('note-discard-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved'), findsOneWidget);

      resize(tester, 420);
      await tester.pumpAndSettle();
      expect(find.text('Unsaved'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a change by the assistant appears, but never over typing', (
      tester,
    ) async {
      await pumpLibrary(tester);
      final notes = container.read(notesServiceProvider);
      final note = (await notes.listActiveNotes()).firstWhere(
        (note) => note.title == 'Books',
      );
      await tester.tap(find.text('Books'));
      await tester.pumpAndSettle();

      await notes.updateNote(note.id, title: 'Novels');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(title).controller!.text, 'Novels');

      await tester.enterText(title, 'My own title');
      await tester.pump();
      await notes.updateNote(note.id, title: 'Poems');
      await tester.pumpAndSettle();
      expect(find.text('Poems'), findsOneWidget);
      expect(tester.widget<TextField>(title).controller!.text, 'My own title');
      await close(tester);
    });
  });

  testWidgets('Task History opens tasks beside the list and recovers there', (
    tester,
  ) async {
    final recovery = _FakeRecovery();
    await pump(
      tester,
      const TaskHistoryPage(),
      1100,
      overrides: [
        taskRecoveryServiceProvider.overrideWith((ref) async => recovery),
        taskRecoveryAssessmentProvider.overrideWith(
          (ref, id) async => TaskRecoveryAssessment(
            taskId: id,
            taskStatus: AgentTaskStatus.cancelled,
            entryCounts: const {JournalEntryStatus.failed: 1},
            safeMessages: const [],
            unrestoredSnapshotRows: 0,
            restoredSnapshotRows: 0,
            missingSnapshotFiles: 0,
            unknownSnapshotFiles: 0,
          ),
        ),
      ],
      seed: () async {
        for (final name in ['First', 'Second']) {
          await database.agentTaskDao.insertTask(
            AgentTasksCompanion.insert(
              id: name,
              title: Value('$name task'),
              userRequest: name,
              status: const Value(AgentTaskStatus.cancelled),
              createdAt: DateTime(2026),
              completedAt: Value(DateTime(2026)),
            ),
          );
        }
      },
    );
    expect(find.text('Select a task'), findsOneWidget);

    await tester.tap(find.text('First task'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second task'));
    await tester.pumpAndSettle();
    expect(find.text('First task'), findsOneWidget);
    expect(find.text('Task Details'), findsOneWidget);

    await tester.tap(find.text('Retry recovery'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Retry recovery'),
      ),
    );
    await tester.pumpAndSettle();
    expect(recovery.recovered, 'Second');

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Select a task'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the assistant still knows which task is open', (tester) async {
    await pump(
      tester,
      const SizedBox(),
      420,
      seed: () => database.agentTaskDao.insertTask(
        AgentTasksCompanion.insert(
          id: 'task-1',
          title: const Value('A task'),
          userRequest: 'A task',
          status: const Value(AgentTaskStatus.completed),
          createdAt: DateTime(2026),
          completedAt: Value(DateTime(2026)),
        ),
      ),
    );
    final gateway = container.read(appNavigationGatewayProvider);
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          AppPageRoute<void>(
            destination: ApplicationDestinationId.taskHistory,
            builder: (_) => const TaskHistoryPage(),
          ),
        )
        .ignore();
    await tester.pumpAndSettle();

    await tester.tap(find.text('A task'));
    await tester.pumpAndSettle();
    expect(
      gateway.currentView.destination,
      ApplicationDestinationId.taskDetail,
    );
    expect(gateway.currentView.taskId, 'task-1');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      gateway.currentView.destination,
      ApplicationDestinationId.taskHistory,
    );
    await close(tester);
  });

  group('Planner', () {
    final now = DateTime(2026, 12, 22, 10);

    /// The agenda with two events, or the timeline with two due to-dos.
    Future<void> pumpPlanner(
      WidgetTester tester,
      double width, {
      bool showsAgenda = true,
    }) => pump(
      tester,
      const PlannerPage(),
      width,
      overrides: [
        plannerClockProvider.overrideWithValue(() => now),
        if (showsAgenda) opensAgendaView,
      ],
      seed: () async {
        final scheduling = container.read(schedulingServiceProvider);
        for (final title in ['Pay rent', 'Water plants']) {
          final at = now.add(const Duration(hours: 1));
          if (showsAgenda) {
            await scheduling.createEvent(
              title: title,
              startAt: at,
              endAt: at.add(const Duration(hours: 1)),
            );
          } else {
            await scheduling.createTodo(title: title, dueAt: at);
          }
        }
      },
    );
    final field = find.byKey(const ValueKey('planner-title-field'));

    for (final width in [420.0, 700.0]) {
      testWidgets('uses a sheet at $width', (tester) async {
        await pumpPlanner(tester, width);
        expect(field, findsNothing);

        await tester.tap(find.text('Pay rent'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(field, findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('edits beside the agenda at 1100', (tester) async {
      await pumpPlanner(tester, 1100);
      // The reminders have the pane until something is opened.
      final reminders = find.byType(CalendarReminderPanel);
      expect(reminders, findsOneWidget);

      await tester.tap(find.text('Pay rent'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(reminders, findsNothing);
      expect(find.text('Water plants'), findsOneWidget);

      await tester.enterText(field, 'Pay the rent');
      await tester.pump();
      await tester.tap(find.text('Water plants'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('planner-discard-cancel')));
      await tester.pumpAndSettle();

      resize(tester, 420);
      await tester.pumpAndSettle();
      expect(find.text('Pay the rent'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('planner-save')));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(find.text('Pay the rent'), findsOneWidget);
      await close(tester);
    });

    testWidgets('completing the open to-do clears the pane', (tester) async {
      await pumpPlanner(tester, 1100, showsAgenda: false);
      await tester.tap(find.text('Pay rent'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(field, findsNothing);
      expect(find.byType(CalendarReminderPanel), findsOneWidget);
      await close(tester);
    });
  });

  for (final (width, sideBySide) in [
    (420.0, false),
    (700.0, false),
    (1100.0, true),
  ]) {
    testWidgets('Finances at $width: columns are $sideBySide', (tester) async {
      await pump(
        tester,
        const FinancesPage(),
        width,
        seed: () async {
          await container
              .read(financeServiceProvider)
              .createTransaction(
                kind: 'expense',
                amountMinor: 1280,
                currency: 'EUR',
                note: 'Coffee beans',
                occurredAt: DateTime.now(),
              );
        },
      );
      final overview = tester.getTopLeft(find.text('Last six months'));
      final transactions = tester.getTopLeft(find.text('Transactions'));

      expect(transactions.dx > overview.dx, sideBySide);
      expect(transactions.dy < overview.dy, sideBySide);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
