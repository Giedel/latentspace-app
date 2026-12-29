import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/attached_text.dart';
import 'package:latentspace/core/export/file_chooser.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/shell/widgets/assistant_composer.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_file_chooser.dart';

class _Chat extends ChatController {
  _Chat(this._initial);

  final ChatState _initial;
  final cancelled = <String>[];
  final sent = <String>[];
  final attached = <String?>[];

  @override
  ChatState build() => _initial;

  @override
  Future<void> sendMessage(
    String text, {
    bool enableFilesystem = false,
    AttachedText? attachment,
  }) async {
    sent.add(text);
    attached.add(attachment?.name);
  }

  @override
  Future<void> startAgentTask(
    String text, {
    bool enableFilesystem = false,
    AttachedText? attachment,
    Object? existingInteraction,
    String? existingAssistantMessageId,
    Object? memorySnapshot,
    Object? actions,
    String introduction = '',
  }) async => sent.add('$text, files: $enableFilesystem');

  @override
  Future<void> cancelChat({bool keepsAnswer = false}) async =>
      cancelled.add('chat');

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

  testWidgets('workspace files cover one message, without a dialog', (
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

    await tester.tap(find.byTooltip('Add to message'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use workspace files'));
    await tester.pumpAndSettle();
    expect(find.text('Workspace files'), findsOneWidget);
    expect(find.text('Message about your files'), findsOneWidget);
    await send('Create a list');
    await send('Thanks');
    expect(chat.sent, ['Create a list, files: true', 'Thanks']);
    expect(tester.takeException(), isNull);
  });

  group('attaching a text file', () {
    late _Chat chat;
    late FakeFileChooser chooser;

    ChosenFile file(String name, List<int> bytes) =>
        ChosenFile(name: name, content: Stream.value(bytes));

    Future<void> open(WidgetTester tester, {double textScale = 1}) async {
      chat = _Chat(const ChatState());
      chooser = FakeFileChooser();
      tester.view.physicalSize = const Size(420, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatControllerProvider.overrideWith(() => chat),
            fileChooserProvider.overrideWithValue(chooser),
          ],
          child: MaterialApp(
            builder: (context, page) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: page!,
            ),
            home: const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: AssistantComposer(),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> attach(WidgetTester tester, ChosenFile? picked) async {
      chooser.file = picked;
      await tester.tap(find.byTooltip('Add to message'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attach a text file'));
      await tester.pumpAndSettle();
    }

    Future<void> send(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
    }

    testWidgets('goes with one message only', (tester) async {
      await open(tester);
      await attach(tester, file('notes.txt', utf8.encode('Buy milk')));
      expect(find.text('notes.txt'), findsOneWidget);
      expect(find.text('Message about this file'), findsOneWidget);

      await send(tester, 'Sum this up');
      expect(find.text('notes.txt'), findsNothing);
      await send(tester, 'Thanks');
      expect(chat.attached, ['notes.txt', null]);
    });

    testWidgets('can be removed, and cancelling keeps the earlier file', (
      tester,
    ) async {
      await open(tester);
      await attach(tester, file('notes.txt', utf8.encode('Buy milk')));
      await attach(tester, null);
      expect(find.text('notes.txt'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await send(tester, 'Hello');
      expect(chat.attached, [null]);
    });

    testWidgets('says why a file cannot be used', (tester) async {
      await open(tester);
      await attach(tester, file('photo.jpg', const [0xff, 0xd8, 0xff]));
      expect(find.textContaining('Only plain text files'), findsOneWidget);
      await attach(tester, file('empty.txt', utf8.encode('  ')));
      expect(find.textContaining('has no text'), findsOneWidget);
      await attach(
        tester,
        ChosenFile(name: 'a.txt', content: Stream.error(StateError('gone'))),
      );
      expect(find.textContaining('could not be read'), findsOneWidget);
      expect(find.textContaining('gone'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Never mind');
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be read'), findsNothing);
    });

    testWidgets('fits a long name at 200% text and says it was cut', (
      tester,
    ) async {
      await open(tester, textScale: 2);
      await attach(
        tester,
        file('${'long name ' * 12}.txt', utf8.encode('word ' * 5000)),
      );
      expect(find.textContaining('beginning only'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Stop cancels a plain answer', (tester) async {
    expect(await stop(tester, const ChatState(isGenerating: true)), ['chat']);
  });
}
