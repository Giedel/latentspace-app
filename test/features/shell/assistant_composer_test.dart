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

  @override
  ChatState build() => _initial;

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

  testWidgets('Stop cancels a plain answer', (tester) async {
    expect(await stop(tester, const ChatState(isGenerating: true)), ['chat']);
  });
}
