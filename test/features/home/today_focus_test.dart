import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/features/history/pages/task_detail_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester, [Size size = const Size(500, 1200)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

Future<AppDatabase> _pumpHome(
  WidgetTester tester, {
  required Future<void> Function(AppDatabase database) seed,
}) async {
  final database = createTestDatabase();
  addTearDown(database.close);
  await seed(database);
  await tester.pumpWidget(
    ProviderScope(
      overrides: readyAppOverrides(database),
      child: const LatentSpaceApp(),
    ),
  );
  await tester.pumpAndSettle();
  return database;
}

Future<void> _insertTask(
  AppDatabase database, {
  required String id,
  required String request,
  required String status,
  String? title,
  DateTime? createdAt,
  DateTime? completedAt,
}) async {
  await database.agentTaskDao.insertTask(
    AgentTasksCompanion.insert(
      id: id,
      userRequest: request,
      title: Value(title),
      status: Value(status),
      createdAt: createdAt ?? DateTime.now(),
      completedAt: Value(completedAt),
    ),
  );
}

void main() {
  testWidgets(
    'Needs attention lists a real failed task instead of an overview',
    (tester) async {
      _useSurface(tester);
      await _pumpHome(
        tester,
        seed: (database) async {
          await _insertTask(
            database,
            id: 'task-failed',
            request: 'Organize notes',
            title: 'Organize notes',
            status: AgentTaskStatus.failed,
            completedAt: DateTime.now().subtract(const Duration(hours: 2)),
          );
        },
      );

      expect(find.text('Needs attention (1)'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('today-focus-task-failed')),
          matching: find.text('Organize notes'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('today-focus-task-failed')),
          matching: find.textContaining('Failed'),
        ),
        findsOneWidget,
      );
      // The old dashboard summary is gone entirely.
      expect(find.text('Workspace overview'), findsNothing);

      await _disposeApp(tester);
    },
  );

  testWidgets('interrupted tasks appear and completed tasks stay out', (
    tester,
  ) async {
    _useSurface(tester);
    await _pumpHome(
      tester,
      seed: (database) async {
        await _insertTask(
          database,
          id: 'task-interrupted',
          request: 'Sync the library',
          title: 'Sync the library',
          status: AgentTaskStatus.interrupted,
        );
        await _insertTask(
          database,
          id: 'task-completed',
          request: 'Write the summary',
          title: 'Write the summary',
          status: AgentTaskStatus.completed,
          completedAt: DateTime.now(),
        );
      },
    );

    expect(
      find.byKey(const ValueKey('today-focus-task-interrupted')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('today-focus-task-completed')),
      findsNothing,
    );

    await _disposeApp(tester);
  });

  testWidgets('Needs attention shows an honest empty state', (tester) async {
    _useSurface(tester);
    await _pumpHome(tester, seed: (_) async {});

    expect(find.byKey(const ValueKey('today-focus-empty')), findsOneWidget);
    expect(find.text(AppStrings.attentionEmpty), findsOneWidget);
    expect(find.textContaining('Needs attention'), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('a focus item opens its existing task detail page', (
    tester,
  ) async {
    _useSurface(tester);
    await _pumpHome(
      tester,
      seed: (database) async {
        await _insertTask(
          database,
          id: 'task-open',
          request: 'Retry the import',
          title: 'Retry the import',
          status: AgentTaskStatus.failed,
          completedAt: DateTime.now(),
        );
      },
    );

    await tester.tap(
      find.byKey(const ValueKey('today-focus-task-open')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(find.byType(TaskDetailPage), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('Needs attention fits a narrow screen without overflow', (
    tester,
  ) async {
    _useSurface(tester, const Size(320, 900));
    await _pumpHome(
      tester,
      seed: (database) async {
        await _insertTask(
          database,
          id: 'task-narrow',
          request: 'A very long agent request that needs to wrap somewhere',
          status: AgentTaskStatus.failed,
          completedAt: DateTime.now(),
        );
      },
    );

    expect(find.text('Needs attention (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _disposeApp(tester);
  });
}
