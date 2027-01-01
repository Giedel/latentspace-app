import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/history/pages/task_detail_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/history/providers/history_providers.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/library/providers/library_providers.dart';
import 'package:latentspace/features/memory/pages/memory_page.dart';
import 'package:latentspace/features/memory/providers/memory_providers.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/calendar_providers.dart';
import 'package:latentspace/features/todos/providers/todos_providers.dart';
import 'package:latentspace/shared/widgets/app_skeleton.dart';
import 'package:material_ui/material_ui.dart';

final _task = AgentTask(
  id: 'task',
  title: 'Tidy notes',
  userRequest: 'Tidy my notes',
  status: AgentTaskStatus.completed,
  attemptCount: 1,
  validationStatus: 'not_required',
  createdAt: DateTime(2026),
);

Stream<T> _failing<T>() => Stream.error(StateError('raw database failure'));

Future<void> _pump(
  WidgetTester tester,
  Widget page,
  List<Override> overrides,
) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: overrides,
      child: MaterialApp(home: Scaffold(body: page)),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('a skeleton stands in while loading', () {
    for (final (name, page, loading, skeletons) in [
      (
        'Library',
        const LibraryPage(),
        [
          activeNotesProvider.overrideWith((ref) => Completer<Never>().future),
          todosProvider.overrideWith((ref) => Completer<Never>().future),
        ],
        // The to-dos and the notes each have their own.
        2,
      ),
      (
        'Memory',
        const MemoryPage(),
        [memoriesListProvider.overrideWith((ref) => Completer<Never>().future)],
        1,
      ),
      (
        'Planner',
        const PlannerPage(),
        [calendarDataProvider.overrideWith((ref) => Completer<Never>().future)],
        1,
      ),
      (
        'Finances',
        const FinancesPage(),
        [
          financeMonthDataProvider.overrideWith(
            (ref) => Completer<Never>().future,
          ),
        ],
        1,
      ),
      (
        'Task History',
        const TaskHistoryPage(),
        [terminalTasksProvider.overrideWith((ref) => const Stream.empty())],
        1,
      ),
      (
        'Task Detail',
        const TaskDetailPage(taskId: 'task'),
        [taskByIdProvider.overrideWith((ref, id) => const Stream.empty())],
        1,
      ),
    ]) {
      testWidgets('on $name', (tester) async {
        await _pump(tester, page, loading);

        expect(find.byType(AppSkeleton), findsNWidgets(skeletons));
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });
    }
  });

  group('a failure is explained and can be retried', () {
    testWidgets('on Task History', (tester) async {
      var loads = 0;
      await _pump(tester, const TaskHistoryPage(), [
        terminalTasksProvider.overrideWith(
          (ref) => loads++ == 0 ? _failing() : Stream.value([_task]),
        ),
      ]);
      expect(find.text('Assistant activity is unavailable'), findsOneWidget);
      expect(find.textContaining('raw database failure'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text('Tidy notes'), findsOneWidget);
    });

    testWidgets('on Task Detail', (tester) async {
      var loads = 0;
      await _pump(tester, const TaskDetailPage(taskId: 'task'), [
        taskByIdProvider.overrideWith(
          (ref, id) => loads++ == 0 ? _failing() : Stream.value(null),
        ),
      ]);
      expect(find.text('This task is unavailable'), findsOneWidget);
      expect(find.textContaining('raw database failure'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text('Task not found'), findsOneWidget);
    });

    for (final failsOnActivity in [true, false]) {
      final what = failsOnActivity ? 'activity' : 'tool calls';
      testWidgets('for the $what of a task', (tester) async {
        var loads = 0;
        Stream<List<T>> load<T>({required bool fails}) {
          if (!fails) return Stream.value(const []);
          return loads++ == 0 ? _failing() : Stream.value(const []);
        }

        await _pump(tester, const TaskDetailPage(taskId: 'task'), [
          taskByIdProvider.overrideWith((ref, id) => Stream.value(_task)),
          taskRecoveryAssessmentProvider.overrideWith((ref, id) => null),
          taskEventsProvider.overrideWith(
            (ref, id) => load(fails: failsOnActivity),
          ),
          taskToolCallsProvider.overrideWith(
            (ref, id) => load(fails: !failsOnActivity),
          ),
        ]);
        final message = find.textContaining('The $what could not be loaded');
        expect(message, findsOneWidget);
        expect(find.textContaining('raw database failure'), findsNothing);

        await tester.ensureVisible(find.text('Try again'));
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();

        expect(message, findsNothing);
      });
    }
  });
}
