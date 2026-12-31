import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/shared/widgets/empty_state.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/ready_app.dart';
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
  testWidgets('dashboard does not show the AI runtime test entry', (
    tester,
  ) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: readyAppOverrides(database),
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Local AI runtime'), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('a finished task is under Assistant activity, not on Home', (
    tester,
  ) async {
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
        overrides: readyAppOverrides(database),
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dashboard Seed Task'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(AppStrings.taskHistory));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.taskHistory));
    await tester.pumpAndSettle();
    expect(find.text('Dashboard Seed Task'), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('Assistant activity has an empty state without finished tasks', (
    tester,
  ) async {
    _useSurface(tester);
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: readyAppOverrides(database),
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(AppStrings.taskHistory));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.taskHistory));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyState), findsOneWidget);

    await _disposeApp(tester);
  });
}
