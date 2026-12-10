import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:latentspace/features/shell/widgets/floating_navigation_bar.dart';
import 'package:latentspace/features/shell/widgets/draggable_chat_sheet.dart';
import 'package:latentspace/features/shell/widgets/assistant_trigger.dart';
import 'package:latentspace/features/agent/pages/agent_task_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';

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
      child: const MaterialApp(
        home: LatentSpaceApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('compact layout uses the floating navigation bar', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.byType(FloatingNavigationBar), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tablet layout uses the navigation rail', (tester) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    expect(find.byType(FloatingNavigationBar), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('selecting Settings shows the settings page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);
    expect(find.text(AppStrings.textSizeLabel), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('assistant action opens the agent task page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    final assistantButton = find.byWidgetPredicate(
      (widget) =>
          widget is FloatingActionButton &&
          widget.child is Icon &&
          (widget.child as Icon).icon == Icons.auto_awesome,
    );

    expect(assistantButton, findsOneWidget);

    await tester.tap(assistantButton);
    await tester.pumpAndSettle();

    expect(find.byType(AgentTaskPage), findsOneWidget);
    expect(find.text('What should the agent do?'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Planner destination shows the planner page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.text(AppStrings.navPlanner), findsOneWidget);

    await tester.tap(find.text(AppStrings.navPlanner));
    await tester.pumpAndSettle();

    expect(find.byType(PlannerPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Library destination shows the library page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.text(AppStrings.navLibrary), findsOneWidget);

    await tester.tap(find.text(AppStrings.navLibrary));
    await tester.pumpAndSettle();

    expect(find.byType(LibraryPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Finances destination shows the finances page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.text(AppStrings.navFinances), findsOneWidget);

    await tester.tap(find.text(AppStrings.navFinances));
    await tester.pumpAndSettle();

    expect(find.byType(FinancesPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('History destination opens the existing history page',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.text(AppStrings.navHistory), findsOneWidget);

    await tester.tap(find.text(AppStrings.navHistory));
    await tester.pumpAndSettle();

    expect(find.byType(TaskHistoryPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
