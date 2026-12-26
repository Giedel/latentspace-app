import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/widgets/chat_message_bubble.dart';
import 'package:latentspace/features/shell/controllers/assistant_overlay_controller.dart';
import 'package:latentspace/features/shell/widgets/assistant_overlay.dart';
import 'package:latentspace/features/shell/widgets/assistant_composer.dart';
import 'package:latentspace/features/shell/widgets/assistant_trigger.dart';
import 'package:latentspace/features/shell/widgets/draggable_chat_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester, [Size size = const Size(420, 900)]) {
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
  _appContainer = ProviderContainer(
    overrides: [appDatabaseProvider.overrideWithValue(_appDatabase)],
  );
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

Future<void> _closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  _appContainer.dispose();
  await tester.pump(const Duration(milliseconds: 10));
  await _appDatabase.close();
}

Future<void> _seedConversation(AppDatabase database) async {
  final now = DateTime(2026, 1, 1, 9);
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
}

Future<void> _openAssistant(WidgetTester tester) async {
  await tester.tap(find.byType(AssistantTrigger));
  await tester.pumpAndSettle();
}

/// Taps the dimmed area above the panel, which closes the assistant.
Future<void> _dismissAssistant(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the assistant panel has no chat header', (tester) async {
    _useSurface(tester);
    await _pumpApp(tester);

    await _openAssistant(tester);

    expect(find.byType(AssistantOverlay), findsOneWidget);
    expect(find.text('On-device assistant'), findsNothing);
    expect(find.byTooltip('New chat'), findsNothing);
    expect(find.byTooltip('Close'), findsNothing);
    // The sheet handle is the only chrome left above the conversation.
    expect(find.byKey(const Key('assistant-sheet-handle')), findsOneWidget);
    expect(find.text('How can I help?'), findsOneWidget);

    await _closeApp(tester);
  });

  testWidgets('keeps a typed draft when the model is still loading', (
    tester,
  ) async {
    _useSurface(tester);
    final container = await _pumpApp(tester);
    await _openAssistant(tester);

    final composer = find.byType(AssistantComposer);
    final field = find.descendant(
      of: composer,
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'Keep this draft');
    await tester.pump();

    expect(find.text('Your assistant is still loading.'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();

    expect(tester.widget<TextField>(field).controller!.text, 'Keep this draft');
    expect(container.read(chatControllerProvider).conversationId, isNull);

    await _closeApp(tester);
  });

  testWidgets('reopening after a close starts a fresh conversation', (
    tester,
  ) async {
    _useSurface(tester);
    final container = await _pumpApp(tester, seed: _seedConversation);

    await tester.tap(find.text('Seeded chat'));
    await tester.pumpAndSettle();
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

    await _dismissAssistant(tester);
    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.closed,
    );

    await _openAssistant(tester);

    final chat = container.read(chatControllerProvider);
    expect(chat.conversationId, isNull);
    expect(chat.messages, isEmpty);
    expect(
      find.descendant(
        of: find.byType(AssistantOverlay),
        matching: find.byType(ChatMessageBubble),
      ),
      findsNothing,
    );
    expect(find.text('How can I help?'), findsOneWidget);

    await _closeApp(tester);
  });

  testWidgets('a rebuild does not reset the open conversation', (tester) async {
    _useSurface(tester);
    final container = await _pumpApp(tester, seed: _seedConversation);

    await tester.tap(find.text('Seeded chat'));
    await tester.pumpAndSettle();

    // Switching to the wide rail layout rebuilds the shell while the assistant
    // stays open; the loaded conversation must survive that rebuild.
    _useSurface(tester, const Size(1100, 900));
    await tester.pumpAndSettle();

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );
    expect(container.read(chatControllerProvider).conversationId, 'conv-1');
    expect(
      find.descendant(
        of: find.byType(AssistantOverlay),
        matching: find.byType(ChatMessageBubble),
      ),
      findsOneWidget,
    );

    await _closeApp(tester);
  });

  testWidgets('a bounced drag does not reset the open conversation', (
    tester,
  ) async {
    _useSurface(tester);
    final container = await _pumpApp(tester, seed: _seedConversation);

    await tester.tap(find.text('Seeded chat'));
    await tester.pumpAndSettle();

    await tester.timedDrag(
      find.byKey(const Key('assistant-sheet-handle')),
      const Offset(0, 100),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();

    expect(
      container.read(assistantOverlayControllerProvider),
      AssistantOverlayState.open,
    );
    expect(container.read(chatControllerProvider).conversationId, 'conv-1');

    await _closeApp(tester);
  });

  testWidgets('the sheet still opens from the wide navigation rail', (
    tester,
  ) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    await _openAssistant(tester);

    expect(find.byType(DraggableAssistantSheet), findsOneWidget);

    await _closeApp(tester);
  });
}
