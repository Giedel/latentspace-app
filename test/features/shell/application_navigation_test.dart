import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/navigation/app_navigation_gateway.dart';
import 'package:latentspace/features/history/pages/task_detail_page.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/library/pages/library_page.dart';
import 'package:latentspace/features/memory/pages/memory_page.dart';
import 'package:latentspace/features/planner/pages/planner_page.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:latentspace/features/todos/pages/todos_page.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:latentspace/features/shell/widgets/assistant_overlay.dart';
import 'package:latentspace/features/shell/widgets/assistant_trigger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../helpers/home_scroll.dart';
import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

late ProviderContainer _container;
late AppDatabase _database;

Future<void> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _database = createTestDatabase();
  _container = ProviderContainer(overrides: readyAppOverrides(_database));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _container,
      child: const LatentSpaceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  _container.dispose();
  await tester.pump(const Duration(milliseconds: 10));
  await _database.close();
}

Future<void> _openDestination(
  WidgetTester tester,
  ApplicationDestinationId destination, {
  String? taskId,
}) async {
  final result = await _container
      .read(appNavigationGatewayProvider)
      .openDestination(destination, taskId: taskId);
  expect(result.isOpened, isTrue);
  await tester.pumpAndSettle();
}

int _selectedTab(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack)).index ?? 0;

void main() {
  testWidgets('opens supported pushed destinations from normal app state', (
    tester,
  ) async {
    await _pumpApp(tester);
    final gateway = _container.read(appNavigationGatewayProvider);
    expect(gateway.currentView.destination, ApplicationDestinationId.home);

    await _openDestination(tester, ApplicationDestinationId.settings);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(gateway.currentView.destination, ApplicationDestinationId.settings);

    // Returning to a primary tab pops pushed pages and restores the shell.
    await _openDestination(tester, ApplicationDestinationId.calendar);
    expect(find.byType(SettingsPage), findsNothing);
    expect(_selectedTab(tester), 1);
    expect(gateway.currentView.destination, ApplicationDestinationId.calendar);

    await _openDestination(tester, ApplicationDestinationId.notes);
    expect(_selectedTab(tester), 2);
    expect(find.byType(LibraryPage), findsOneWidget);
    expect(gateway.currentView.destination, ApplicationDestinationId.notes);

    await _openDestination(tester, ApplicationDestinationId.finances);
    expect(_selectedTab(tester), 3);
    expect(gateway.currentView.destination, ApplicationDestinationId.finances);

    await _openDestination(tester, ApplicationDestinationId.home);
    expect(_selectedTab(tester), 0);
    expect(gateway.currentView.destination, ApplicationDestinationId.home);

    await _openDestination(tester, ApplicationDestinationId.memory);
    expect(find.byType(MemoryPage), findsOneWidget);
    expect(gateway.currentView.destination, ApplicationDestinationId.memory);

    await _openDestination(tester, ApplicationDestinationId.taskHistory);
    expect(find.byType(TaskHistoryPage), findsOneWidget);
    expect(
      gateway.currentView.destination,
      ApplicationDestinationId.taskHistory,
    );

    final task = await _container
        .read(agentTaskRepositoryProvider)
        .create(userRequest: 'Open detail', id: 'task-detail-1');
    await _openDestination(
      tester,
      ApplicationDestinationId.taskDetail,
      taskId: task.id,
    );
    expect(find.byType(TaskDetailPage), findsOneWidget);
    expect(
      gateway.currentView.destination,
      ApplicationDestinationId.taskDetail,
    );
    expect(gateway.currentView.taskId, task.id);

    await _closeApp(tester);
  });

  testWidgets('navigation from the assistant overlay preserves the overlay', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();
    expect(
      _container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );
    expect(find.byType(AssistantOverlay), findsOneWidget);

    await _openDestination(tester, ApplicationDestinationId.calendar);
    expect(_selectedTab(tester), 1);
    expect(find.byType(PlannerPage), findsOneWidget);
    expect(find.byType(AssistantOverlay), findsOneWidget);
    expect(
      _container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );

    await _openDestination(tester, ApplicationDestinationId.settings);
    expect(find.byType(SettingsPage), findsOneWidget);
    // The global overlay stays above pushed pages so pending approvals and
    // task progress remain visible.
    expect(find.byType(AssistantOverlay), findsOneWidget);
    expect(
      _container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );

    await _closeApp(tester);
  });

  testWidgets('tracks current page from manual navigation and unknown routes', (
    tester,
  ) async {
    await _pumpApp(tester);
    final gateway = _container.read(appNavigationGatewayProvider);

    await tester.tap(find.byKey(const ValueKey('nav-notes')));
    await tester.pumpAndSettle();
    expect(gateway.currentView.destination, ApplicationDestinationId.notes);

    await tester.tap(find.byIcon(Symbols.account_circle_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(gateway.currentView.destination, ApplicationDestinationId.settings);

    final navigator = gateway.navigatorKey.currentState!;
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Unknown page')),
      ),
    );
    await tester.pumpAndSettle();
    expect(gateway.currentView.destination, isNull);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(gateway.currentView.destination, ApplicationDestinationId.settings);

    await _closeApp(tester);
  });

  testWidgets('to-dos open from Home and by the assistant', (tester) async {
    await _pumpApp(tester);
    final gateway = _container.read(appNavigationGatewayProvider);
    await tapOnHome(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('home-todos')),
        matching: find.text('See all'),
      ),
    );
    expect(find.byType(TodosPage), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(gateway.currentView.destination, ApplicationDestinationId.todos);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(gateway.currentView.destination, ApplicationDestinationId.home);

    await _openDestination(tester, ApplicationDestinationId.todos);
    expect(find.byType(TodosPage), findsOneWidget);
    await _closeApp(tester);
  });

  testWidgets('to-dos are a dialog on a large window', (tester) async {
    await _pumpApp(tester);
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    final gateway = _container.read(appNavigationGatewayProvider);
    await _openDestination(tester, ApplicationDestinationId.notes);
    await _openDestination(tester, ApplicationDestinationId.todos);
    expect(
      find.ancestor(of: find.byType(TodosPage), matching: find.byType(Dialog)),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(TodosPage)).width, lessThan(700));
    expect(gateway.currentView.destination, ApplicationDestinationId.todos);

    // A question over the dialog leaves the page as it is.
    await tester.tap(find.byKey(const ValueKey('todo-list-new')));
    await tester.pumpAndSettle();
    expect(gateway.currentView.destination, ApplicationDestinationId.todos);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(gateway.currentView.destination, ApplicationDestinationId.todos);

    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(TodosPage), findsNothing);
    expect(gateway.currentView.destination, ApplicationDestinationId.notes);
    await _closeApp(tester);
  });
}
