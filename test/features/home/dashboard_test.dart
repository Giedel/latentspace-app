import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_controller.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_state.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(500, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  testWidgets('dashboard shows a real finished task', (tester) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);

    await database.agentTaskDao.insertTask(
      AgentTasksCompanion.insert(
        id: 'task-1',
        userRequest: 'Create a note',
        title: const Value('Dashboard Seed Task'),
        status: const Value(AgentTaskStatus.completed),
        resultPayload: const Value('done'),
        createdAt: DateTime(2026, 1, 1, 9),
        completedAt: Value(DateTime(2026, 1, 1, 9, 5)),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dashboard Seed Task'), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('dashboard shows an empty state without finished tasks', (
    tester,
  ) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.recentTasksEmptyTitle), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets(
    'dashboard never claims readiness before model loading succeeds',
    (tester) async {
      _useSurface(tester);
      final database = createTestDatabase();
      addTearDown(database.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(database)],
          child: const LatentSpaceApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      final runtime = container.read(modelRuntimeControllerProvider.notifier);
      for (final status in ModelRuntimeStatus.values) {
        runtime.state = ModelRuntimeState(status: status);
        await tester.pump();
        if (status == ModelRuntimeStatus.ready) {
          expect(find.text('Your assistant is ready'), findsOneWidget);
        } else {
          expect(find.text('Your assistant is ready'), findsNothing);
        }
      }

      runtime.state = const ModelRuntimeState(
        status: ModelRuntimeStatus.checking,
      );
      await tester.pump();
      expect(find.text('Local AI runtime'), findsNothing);
      expect(find.text('Getting your assistant ready'), findsOneWidget);

      await _disposeApp(tester);
    },
  );
}
