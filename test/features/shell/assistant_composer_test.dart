import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/shell/widgets/assistant_composer.dart';
import 'package:material_ui/material_ui.dart';

class _Chat extends ChatController {
  _Chat(this._initial);

  final ChatState _initial;
  final cancelled = <String>[];
  final sent = <String>[];

  @override
  ChatState build() => _initial;

  @override
  Future<void> sendMessage(
    String text, {
    bool enableFilesystem = false,
  }) async => sent.add(text);

  @override
  Future<void> startAgentTask(
    String text, {
    bool enableFilesystem = false,
    Object? existingInteraction,
    String? existingAssistantMessageId,
    Object? memorySnapshot,
    Object? actions,
    String introduction = '',
  }) async => sent.add('$text, files: $enableFilesystem');

  @override
  Future<void> cancelChat() async => cancelled.add('chat');

  @override
  Future<void> cancelAgentTask() async => cancelled.add('agent');
}

void main() {
  Future<List<String>> stop(WidgetTester tester, ChatState state) async {
    final chat = _Chat(state);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [chatControllerProvider.overrideWith(() => chat)],
        child: const MaterialApp(home: Scaffold(body: AssistantComposer())),
      ),
    );
    await tester.tap(find.byTooltip('Stop'));
    return chat.cancelled;
  }

  testWidgets('Stop cancels an agent task that a message started', (
    tester,
  ) async {
    const state = ChatState(
      isGenerating: true,
      agent: AgentTaskSessionState(
        phase: AgentSessionPhase.awaitingUnderstanding,
      ),
    );
    expect(await stop(tester, state), ['agent']);
  });

  testWidgets('the files button covers one message, without a dialog', (
    tester,
  ) async {
    final chat = _Chat(const ChatState());
    // Mounted like in the app: above the Navigator, where dialogs cannot open.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [chatControllerProvider.overrideWith(() => chat)],
        child: MaterialApp(
          builder: (_, _) => Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => const Scaffold(body: AssistantComposer()),
              ),
            ],
          ),
        ),
      ),
    );
    Future<void> send(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
    }

    await tester.tap(find.byTooltip('Use workspace files'));
    await tester.pump();
    expect(find.text('Message about your files'), findsOneWidget);
    await send('Create a list');
    await send('Thanks');
    expect(chat.sent, ['Create a list, files: true', 'Thanks']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Stop cancels a plain answer', (tester) async {
    expect(await stop(tester, const ChatState(isGenerating: true)), ['chat']);
  });
}
