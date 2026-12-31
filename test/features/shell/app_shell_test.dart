import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/features/chat/widgets/chat_message_bubble.dart';
import 'package:latentspace/features/history/pages/task_history_page.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:latentspace/features/shell/widgets/app_navigation_rail.dart';
import 'package:latentspace/features/shell/widgets/assistant_overlay.dart';
import 'package:latentspace/features/shell/widgets/assistant_trigger.dart';
import 'package:latentspace/features/shell/widgets/draggable_chat_sheet.dart';
import 'package:latentspace/features/shell/widgets/floating_navigation_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/home_scroll.dart';
import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

import 'package:material_symbols_icons/symbols.dart';

void _useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

late ProviderContainer _appContainer;
late AppDatabase _appDatabase;

Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  Future<void> Function(AppDatabase database)? seed,
}) async {
  _appDatabase = createTestDatabase();
  _appContainer = ProviderContainer(overrides: readyAppOverrides(_appDatabase));
  if (seed != null) await seed(_appDatabase);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: _appContainer,
      child: const LatentSpaceApp(),
    ),
  );
  await tester.pumpAndSettle();
  return _appContainer;
}

/// Tears the app down in the order the fake-async test clock requires: the
/// widget tree first, then the container, one pump, and finally the database.
Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  _appContainer.dispose();
  await tester.pump(const Duration(milliseconds: 10));
  await _appDatabase.close();
}

Finder _bottomNavItem(String destination) =>
    find.byKey(ValueKey('nav-$destination'));

int _selectedTab(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack)).index ?? 0;

void main() {
  testWidgets('compact layout uses only the floating navigation bar', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(find.byType(FloatingNavigationBar), findsOneWidget);
    expect(find.byType(AppNavigationRail), findsNothing);

    await _closeApp(tester);
  });

  testWidgets('wide layout uses only the navigation rail', (tester) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    expect(find.byType(AppNavigationRail), findsOneWidget);
    expect(find.byType(FloatingNavigationBar), findsNothing);

    await _closeApp(tester);
  });

  testWidgets('selecting Settings from the account action shows settings', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.byIcon(Symbols.account_circle_rounded));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);
    expect(find.text(AppStrings.textSizeLabel), findsOneWidget);

    await _closeApp(tester);
  });

  testWidgets('assistant action opens the global overlay', (tester) async {
    _useSurface(tester, const Size(420, 900));
    final container = await _pumpApp(tester);

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.closed,
    );
    expect(find.byType(AssistantTrigger), findsOneWidget);

    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );
    expect(find.byType(DraggableAssistantSheet), findsOneWidget);
    expect(find.byType(AssistantOverlay), findsOneWidget);
    expect(find.text('How can I help?'), findsOneWidget);

    await _closeApp(tester);
  });

  testWidgets('dragging the handle bounces back or dismisses the sheet', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    final container = await _pumpApp(tester);
    final handle = find.byKey(const Key('assistant-sheet-handle'));

    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();
    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );

    // A short drag does not pass the dismiss zone, so the sheet springs back.
    await tester.timedDrag(
      handle,
      const Offset(0, 100),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );

    // A long drag passes the dismiss zone and closes the sheet smoothly.
    await tester.timedDrag(
      handle,
      const Offset(0, 500),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.closed,
    );

    await _closeApp(tester);
  });

  testWidgets('Planner destination switches the embedded page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(_bottomNavItem('calendar'));
    await tester.pumpAndSettle();

    expect(_selectedTab(tester), 1);

    await _closeApp(tester);
  });

  testWidgets('Library destination switches the embedded page', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(_bottomNavItem('notes'));
    await tester.pumpAndSettle();

    expect(_selectedTab(tester), 2);

    await _closeApp(tester);
  });

  testWidgets('Finances destination switches the embedded page', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(_bottomNavItem('finances'));
    await tester.pumpAndSettle();

    expect(_selectedTab(tester), 3);

    await _closeApp(tester);
  });

  testWidgets('History is reachable from Settings', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(AppStrings.taskHistory),
      200,
      scrollable: find
          .descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    await tester.tap(find.text(AppStrings.taskHistory));
    await tester.pumpAndSettle();

    expect(find.byType(TaskHistoryPage), findsOneWidget);

    await _closeApp(tester);
  });

  testWidgets('wide layout assistant action opens the overlay', (tester) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    await tester.tap(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantOverlay), findsOneWidget);

    await _closeApp(tester);
  });

  testWidgets('recent conversation reopens in the assistant overlay', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    final now = DateTime(2026, 1, 1, 9);
    final container = await _pumpApp(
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

    await tapOnHome(tester, find.text('Seeded chat'));

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );
    expect(
      find.descendant(
        of: find.byType(AssistantOverlay),
        matching: find.byType(ChatMessageBubble),
      ),
      findsOneWidget,
    );

    await _closeApp(tester);
  });

  group('Back', () {
    Future<void> goBack(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    AssistantOverlayState panel() =>
        _appContainer.read(assistantOverlayControllerProvider);

    testWidgets('closes the assistant and stays on Home', (tester) async {
      _useSurface(tester, const Size(420, 900));
      await _pumpApp(tester);
      await tester.tap(find.byType(AssistantTrigger));
      await tester.pumpAndSettle();

      await goBack(tester);

      expect(panel(), AssistantOverlayState.closed);
      expect(_selectedTab(tester), 0);
      await _closeApp(tester);
    });

    testWidgets('closes the assistant before the page behind it', (
      tester,
    ) async {
      _useSurface(tester, const Size(420, 900));
      await _pumpApp(tester);
      await tester.tap(find.byIcon(Symbols.account_circle_rounded));
      await tester.pumpAndSettle();
      _appContainer.read(assistantOverlayControllerProvider.notifier).open();
      await tester.pumpAndSettle();

      await goBack(tester);
      expect(panel(), AssistantOverlayState.closed);
      expect(find.byType(SettingsPage), findsOneWidget);

      await goBack(tester);
      expect(find.byType(SettingsPage), findsNothing);
      await _closeApp(tester);
    });

    testWidgets('is requested from Android while the assistant is open', (
      tester,
    ) async {
      final requests = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            requests.add(call.arguments as bool);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      _useSurface(tester, const Size(420, 900));
      await _pumpApp(tester);

      await tester.tap(find.byType(AssistantTrigger));
      await tester.pumpAndSettle();
      expect(requests.last, isTrue);

      await goBack(tester);
      expect(requests.last, isFalse);
      await _closeApp(tester);
    });
  });
}
