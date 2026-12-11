import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/chat/widgets/chat_message_bubble.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:latentspace/features/shell/widgets/assistant_overlay.dart';
import 'package:latentspace/features/shell/widgets/assistant_trigger.dart';
import 'package:latentspace/features/shell/widgets/draggable_chat_sheet.dart';
import 'package:latentspace/features/shell/widgets/floating_navigation_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpApp(
  WidgetTester tester, {
  Future<void> Function(AppDatabase database)? seed,
}) async {
  final database = createTestDatabase();
  addTearDown(database.close);
  if (seed != null) await seed(database);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
      child: const LatentSpaceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _bottomNavItem(String label) => find.descendant(
      of: find.byType(FloatingNavigationBar),
      matching: find.text(label),
    );

int _selectedTab(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack)).index ?? 0;

void main() {
  testWidgets('compact layout uses only the floating navigation bar',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.byType(FloatingNavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('wide layout uses only the navigation rail', (tester) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(FloatingNavigationBar), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('selecting Settings from the account action shows settings',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.byIcon(Icons.account_circle_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);
    expect(find.text(AppStrings.textSizeLabel), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('assistant action opens the global overlay', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.byType(AssistantTrigger), findsOneWidget);

    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();

    expect(find.byType(DraggableAssistantSheet), findsOneWidget);
    expect(find.byType(AssistantOverlay), findsOneWidget);
    expect(find.text('How can I help?'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('assistant overlay can collapse and stays mounted',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();

    expect(find.byType(DraggableAssistantSheet), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('Planner destination switches the embedded page',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(_bottomNavItem(AppStrings.navPlanner));
    await tester.pumpAndSettle();

    expect(_selectedTab(tester), 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('Library destination switches the embedded page',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(_bottomNavItem(AppStrings.navLibrary));
    await tester.pumpAndSettle();

    expect(_selectedTab(tester), 2);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('Finances destination switches the embedded page',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(_bottomNavItem(AppStrings.navFinances));
    await tester.pumpAndSettle();

    expect(_selectedTab(tester), 3);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('History is reachable from the Home dashboard',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    final historyAction = find.text(AppStrings.viewAllHistory);
    await tester.ensureVisible(historyAction);
    await tester.pumpAndSettle();
    await tester.tap(historyAction);
    await tester.pumpAndSettle();

    expect(find.byType(TaskHistoryPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('wide layout assistant action opens the overlay',
      (tester) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantOverlay), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('recent conversation reopens in the assistant overlay',
      (tester) async {
    _useSurface(tester, const Size(420, 900));
    final now = DateTime(2026, 1, 1, 9);
    await _pumpApp(
      tester,
      seed: (database) async {
        await database.conversationDao.insertConversation(
          ConversationsCompanion.insert(
            id: 'conv-1',
            createdAt: now,
            updatedAt: now,
            title: const Value('Seeded chat'),
          ),
        );
        await database.conversationDao.insertMessage(
          ConversationMessagesCompanion.insert(
            id: 'msg-1',
            conversationId: 'conv-1',
            sequence: 1,
            role: 'user',
            status: 'completed',
            createdAt: now,
            content: const Value('Hello from seed'),
          ),
        );
      },
    );

    await tester.tap(find.text('Seeded chat'));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantOverlay), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AssistantOverlay),
        matching: find.byType(ChatMessageBubble),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
