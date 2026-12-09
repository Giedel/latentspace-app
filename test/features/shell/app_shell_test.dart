import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/agent/pages/agent_task_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/shell/widgets/app_navigation_bar.dart';
import 'package:latentspace/features/shell/widgets/app_navigation_rail.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpApp(WidgetTester tester) async {
  final database = createTestDatabase();
  addTearDown(database.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
      child: const LatentSpaceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  testWidgets('compact layout uses the bottom navigation bar', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.byType(AppNavigationBar), findsOneWidget);
    expect(find.byType(AppNavigationRail), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('tablet layout uses the navigation rail', (tester) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    expect(find.byType(AppNavigationRail), findsOneWidget);
    expect(find.byType(AppNavigationBar), findsNothing);

    await _disposeApp(tester);
  });

  testWidgets('selecting Settings shows the settings content', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.text(AppStrings.navSettings));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);
    expect(find.text(AppStrings.textSizeLabel), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('assistant action opens the agent task page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.byKey(const Key('assistant-action')));
    await tester.pumpAndSettle();

    expect(find.byType(AgentTaskPage), findsOneWidget);
    expect(find.text('What should the agent do?'), findsOneWidget);

    await _disposeApp(tester);
  });

  testWidgets('History destination opens the existing history page',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.text(AppStrings.navHistory));
    await tester.pumpAndSettle();

    expect(find.byType(TaskHistoryPage), findsOneWidget);

    await _disposeApp(tester);
  });
}
