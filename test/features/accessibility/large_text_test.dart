import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/history/pages/task_detail_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/library/pages/note_editor_page.dart';
import 'package:latentspace/features/memory/pages/memory_page.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/ready_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;

  setUp(() async {
    database = createTestDatabase();
    await seedSampleData(database);
  });
  tearDown(() => database.close());

  Future<void> pump(WidgetTester tester, Widget app, double width) async {
    // Tall enough to lay out, and so check, everything on the page.
    tester.view.physicalSize = Size(width, 4000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...readyAppOverrides(database),
          plannerClockProvider.overrideWithValue(() => sampleNow),
          financeClockProvider.overrideWithValue(() => sampleNow),
        ],
        child: app,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> check(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  final pages = <String, Widget>{
    'Home': const Scaffold(body: HomePage()),
    'Library': const Scaffold(body: LibraryPage()),
    'New note': const NoteEditorPage(),
    'Planner': const Scaffold(body: PlannerPage()),
    'Finances': const Scaffold(body: FinancesPage()),
    'Memory': const MemoryPage(),
    'Settings': const SettingsPage(),
    'Task History': const TaskHistoryPage(),
    'Task Detail': const TaskDetailPage(taskId: 'task-1'),
  };

  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final width in [360.0, 1100.0]) {
      testWidgets('$name at 200% text and ${width.toInt()} wide', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pump(
          tester,
          MaterialApp(theme: AppTheme.lightTheme, home: page),
          width,
        );
        await check(tester);
        await close(tester);
        semantics.dispose();
      });
    }
  }

  // The menus and forms that open over a page.
  for (final (name, page, buttons) in [
    ('Planner menu', const PlannerPage(), ['planner-add']),
    ('Planner form', const PlannerPage(), ['planner-add', 'planner-add-event']),
    (
      'Transaction form',
      const FinancesPage(),
      ['finances-add-fab', 'finances-add-transaction'],
    ),
    ('Categories', null, ['nav-finances', 'finances-manage-categories']),
  ]) {
    testWidgets('$name at 200% text', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        // Without a page, the button is in the header of the app.
        page == null
            ? const LatentSpaceApp()
            : MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(body: page),
              ),
        360,
      );
      for (final button in buttons) {
        await tester.tap(find.byKey(ValueKey(button)));
        await tester.pumpAndSettle();
      }
      await check(tester);
      await close(tester);
      semantics.dispose();
    });
  }

  for (final width in [360.0, 1100.0]) {
    testWidgets('the shell at 200% text and ${width.toInt()} wide', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const LatentSpaceApp(), width);
      expect(find.byKey(const ValueKey('nav-home')), findsOneWidget);
      await check(tester);
      await close(tester);
      semantics.dispose();
    });
  }
}
