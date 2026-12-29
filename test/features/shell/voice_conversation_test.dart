import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/controllers/voice_conversation_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/shell/widgets/assistant_trigger.dart';
import 'package:latentspace/features/shell/widgets/permission_prompt_card.dart';
import 'package:latentspace/features/shell/widgets/voice_conversation_view.dart';
import 'package:latentspace/features/shell/widgets/voice_orb.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/test_database.dart';

/// A chat whose answers a test writes.
class _Chat extends ChatController {
  final sent = <String>[];
  final cancelled = <bool>[];
  final spoken = <bool>[];
  int _answers = 0;

  @override
  ChatState build() => const ChatState();

  @override
  void setSpoken({required bool isSpoken}) => spoken.add(isSpoken);

  @override
  Future<void> sendMessage(
    String text, {
    bool enableFilesystem = false,
    Object? attachment,
  }) async {
    sent.add(text);
    _answers++;
    write('');
  }

  void write(String text) => state = state.copyWith(
    isGenerating: true,
    streamingMessageId: () => 'answer-$_answers',
    streamingContent: () => text,
  );

  void finish(String text) => state = state.copyWith(
    isGenerating: false,
    isStartingAgent: false,
    streamingMessageId: () => null,
    streamingContent: () => null,
    agent: const AgentTaskSessionState(),
    messages: [
      ...state.messages,
      ConversationMessage(
        id: 'answer-$_answers',
        conversationId: 'chat',
        role: ConversationRole.assistant,
        content: text,
        status: ConversationMessageStatus.completed,
        sequence: _answers,
        createdAt: DateTime(2026, 12, 29),
      ),
    ],
  );

  void fail(String message) => state = state.copyWith(
    isGenerating: false,
    streamingContent: () => null,
    errorMessage: () => message,
  );

  void runTask([ToolPermissionRequest? request]) => state = state.copyWith(
    isGenerating: false,
    isStartingAgent: true,
    streamingContent: () => null,
    agent: state.agent.copyWith(permissionRequest: () => request),
  );

  @override
  Future<void> cancelChat({bool keepsAnswer = false}) async {
    cancelled.add(keepsAnswer);
    state = state.copyWith(
      isGenerating: false,
      streamingMessageId: () => null,
      streamingContent: () => null,
    );
  }
}

void main() {
  late AppDatabase database;
  late FakeSpeechService speech;
  late _Chat chat;
  late ProviderContainer container;

  setUp(() {
    database = createTestDatabase();
    speech = FakeSpeechService();
    chat = _Chat();
  });
  tearDown(() => database.close());

  VoiceConversationState state() =>
      container.read(voiceConversationControllerProvider);

  Future<void> start(WidgetTester tester, {double textScale = 1}) async {
    tester.view
      ..physicalSize = const Size(420, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        speechServiceProvider.overrideWithValue(speech),
        chatControllerProvider.overrideWith(() => chat),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Stack(
              children: [
                Center(
                  child: AssistantTrigger(
                    onTap: () {},
                    onHold: () => container
                        .read(voiceConversationControllerProvider.notifier)
                        .open(),
                  ),
                ),
                const VoiceConversationView(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.byType(AssistantTrigger));
    await tester.pumpAndSettle();
  }

  Future<void> say(
    WidgetTester tester,
    String text, {
    bool isFinal = true,
  }) async {
    speech.say(text, isFinal: isFinal);
    await tester.pumpAndSettle();
  }

  testWidgets('talks back while the answer is still being written', (
    tester,
  ) async {
    await start(tester);
    expect(find.text("I'm listening"), findsOneWidget);
    expect(chat.spoken, [true]);

    await say(tester, 'When does', isFinal: false);
    expect(find.text('When does'), findsOneWidget);
    expect(chat.sent, isEmpty);
    await say(tester, 'When does the ferry leave');
    expect(chat.sent, ['When does the ferry leave']);
    expect(find.text('Thinking…'), findsOneWidget);

    chat.write('It leaves at 9:40. You');
    await tester.pumpAndSettle();
    expect(speech.spoken, ['It leaves at 9:40.']);
    expect(find.text('Speaking'), findsOneWidget);

    chat.finish('It leaves at 9:40. You have time.');
    await tester.pumpAndSettle();
    speech.finishSpeaking();
    await tester.pumpAndSettle();
    expect(speech.spoken.last, 'You have time.');
    speech.finishSpeaking();
    await tester.pumpAndSettle();
    expect(find.text("I'm listening"), findsOneWidget);
  });

  testWidgets('a follow-up interrupts the answer, its own voice does not', (
    tester,
  ) async {
    await start(tester);
    await say(tester, 'Tell me about Lisbon');
    chat.write('Lisbon is a hilly city by the river. It has');
    await tester.pumpAndSettle();

    await say(tester, 'is a hilly city by the river');
    expect(speech.spoken, hasLength(1));

    await say(tester, 'by the river what about', isFinal: false);
    expect(speech.spoken.last, 'stop');
    expect(chat.cancelled, [true]);
    await say(tester, 'by the river what about Porto');
    expect(chat.sent.last, 'what about Porto');
  });

  testWidgets('words before any answer belong to the same request', (
    tester,
  ) async {
    await start(tester);
    await say(tester, 'Remind me to call Ana');
    await say(tester, 'tomorrow at five');
    expect(chat.sent.last, 'Remind me to call Ana tomorrow at five');
  });

  testWidgets('stop only makes it quiet', (tester) async {
    await start(tester);
    await say(tester, 'Tell me a story');
    chat.write('Once there was a ship. ');
    await tester.pumpAndSettle();
    await say(tester, 'stop');
    expect(chat.sent, hasLength(1));
    expect(find.text("I'm listening"), findsOneWidget);
  });

  testWidgets('a tap interrupts where the voice cannot', (tester) async {
    speech.isInterruptible = false;
    await start(tester);
    await say(tester, 'Tell me a story');
    chat.write('Once there was a ship. ');
    await tester.pumpAndSettle();
    expect(find.text('Tap to interrupt'), findsOneWidget);
    await tester.tap(find.byType(VoiceOrb));
    await tester.pumpAndSettle();
    expect(speech.spoken.last, 'stop');
  });

  testWidgets('a task goes on, and what was said meanwhile follows', (
    tester,
  ) async {
    await start(tester);
    await say(tester, 'Add milk to my list');
    chat.runTask();
    await tester.pumpAndSettle();
    await say(tester, 'and what is on it');
    expect(chat.cancelled, isEmpty);
    expect(chat.sent, hasLength(1));

    chat.finish('Milk was added.');
    await tester.pumpAndSettle();
    expect(speech.spoken, ['Milk was added.']);
    speech.finishSpeaking();
    await tester.pumpAndSettle();
    expect(chat.sent.last, 'and what is on it');
  });

  testWidgets('an approval needs a tap, never a word', (tester) async {
    await start(tester, textScale: 2);
    await say(tester, 'Delete my note');
    chat.runTask(
      const ToolPermissionRequest(
        taskId: 'task',
        toolCallId: 'call',
        toolName: 'delete_note',
        risk: ToolRisk.destructive,
        arguments: {'title': 'Trip'},
        reason: 'Deletes a note',
      ),
    );
    await tester.pumpAndSettle();
    expect(speech.spoken, ['I need your OK on the screen.']);
    expect(find.byType(PermissionPromptCard), findsOneWidget);
    speech.finishSpeaking();
    await say(tester, 'yes');
    expect(find.byType(PermissionPromptCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('muting switches the microphone off, not the voice', (
    tester,
  ) async {
    await start(tester);
    await say(tester, 'Tell me a story');
    chat.write('Once there was a ship. ');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Turn microphone off'));
    await tester.pumpAndSettle();
    expect(speech.isConversing, isFalse);
    expect(speech.spoken, isNot(contains('stop')));
    await tester.tap(find.byTooltip('Turn microphone on'));
    await tester.pumpAndSettle();
    expect(speech.isConversing, isTrue);
  });

  testWidgets('ending it stops the microphone and the voice', (tester) async {
    await start(tester);
    await say(tester, 'Tell me a story');
    chat.write('Once there was a ship. ');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('End conversation'));
    await tester.pumpAndSettle();
    expect(state().isOpen, isFalse);
    expect(speech.isConversing, isFalse);
    expect(speech.spoken.last, 'stop');
    expect(chat.spoken.last, isFalse);
    expect(find.byType(VoiceOrb), findsNothing);
  });

  testWidgets('says what went wrong, and can start again', (tester) async {
    await start(tester);
    speech.endConversation(SpeechProblem.permissionDenied);
    await tester.pumpAndSettle();
    expect(find.textContaining('may not use the microphone'), findsOneWidget);
    await tester.tap(find.byTooltip('Try again'));
    await tester.pumpAndSettle();
    expect(find.text("I'm listening"), findsOneWidget);

    await say(tester, 'Hello there');
    chat.fail('The assistant is not ready yet.');
    await tester.pumpAndSettle();
    expect(find.text('The assistant is not ready yet.'), findsOneWidget);
    expect(speech.spoken, ['The assistant is not ready yet.']);
  });

  testWidgets('offers the download of a missing language', (tester) async {
    await start(tester);
    speech.endConversation(SpeechProblem.languageDownloadable);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(speech.downloads, 1);
    expect(find.byTooltip('Try again'), findsOneWidget);
  });

  testWidgets('a device without offline speech gets an explanation', (
    tester,
  ) async {
    speech = FakeSpeechService(listens: false);
    await start(tester);
    expect(find.textContaining('cannot hold a voice'), findsOneWidget);
    expect(speech.isConversing, isFalse);
  });
}
