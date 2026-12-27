import 'dart:async';

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:latentspace/features/chat/services/assistant_intent.dart';

import '../../helpers/test_database.dart';

/// Engine whose token stream is driven by the test.
class _ControllableEngine implements InferenceEngine {
  final List<String> prompts = [];
  StreamController<String>? _active;
  bool cancelCalled = false;
  String intentResponse =
      '{"category":"conversation","outcome":"Answer conversationally","actions":[],"entities":{},"parameters":{},"missing":[],"confidence":0.99,"references":[],"capabilities":[],"clarification_needed":false,"execution_authorized":false,"negative_or_rejected":false}';

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    if (prompt.contains("You are LatentSpace's intent interpreter")) {
      return Stream<String>.fromIterable([intentResponse]);
    }
    _active = StreamController<String>();
    return _active!.stream;
  }

  void emit(String token) => _active!.add(token);

  Future<void> finish() async {
    await _active!.close();
  }

  @override
  Future<void> cancel() async {
    cancelCalled = true;
    await _active?.close();
  }

  @override
  Future<void> dispose() async {}
}

/// Lets pending microtasks and stream events run.
Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 10));

Future<void> _waitFor(
  ProviderContainer container,
  bool Function(ChatState state) predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate(container.read(chatControllerProvider))) return;
    await _pump();
  }
  throw StateError('Timed out waiting for ChatController state');
}

void main() {
  late AppDatabase database;

  setUp(() {
    database = createTestDatabase();
  });

  tearDown(() async {
    await database.close();
  });

  ProviderContainer buildContainer(_ControllableEngine engine) {
    final coordinator = InferenceCoordinator(engine);
    unawaited(coordinator.loadModel('test-model'));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceCoordinatorProvider.overrideWithValue(coordinator),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('ChatState carries and clears pending intent', () {
    const pending = AssistantIntent(
      category: AssistantIntentCategory.ambiguous,
      outcome: 'Add a reminder',
      actions: ['Create reminder'],
      entities: {},
      parameters: {},
      missing: ['time'],
      confidence: 0.8,
      references: [],
      capabilities: ['create_reminder'],
      clarificationNeeded: true,
      executionAuthorized: false,
      negativeOrRejected: false,
    );

    final withPending = const ChatState().copyWith(
      pendingIntent: () => pending,
    );
    expect(withPending.pendingIntent, same(pending));

    final cleared = withPending.copyWith(pendingIntent: () => null);
    expect(cleared.pendingIntent, isNull);
  });

  test('sendMessage streams a response and persists the exchange', () async {
    final engine = _ControllableEngine();
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Hello assistant');
    await _pump();
    expect(engine.prompts, hasLength(2));

    engine.emit('Hi ');
    engine.emit('there');
    await _pump();
    expect(container.read(chatControllerProvider).streamingContent, 'Hi there');

    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);

    final state = container.read(chatControllerProvider);
    expect(state.messages, hasLength(2));
    expect(state.messages.last.content, 'Hi there');
    expect(state.messages.last.status, ConversationMessageStatus.completed);
    expect(state.conversationId, isNotNull);

    final persisted = await container
        .read(conversationManagerProvider)
        .listConversations();
    expect(persisted, hasLength(1));
  });

  test('busyStateRemainsOwnedAcrossPreflightToChatHandoff', () async {
    final engine = _ControllableEngine();
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);
    final busyTransitions = <bool>[];
    final subscription = container.listen(
      chatControllerProvider,
      (previous, next) => busyTransitions.add(next.isGenerating),
    );

    await controller.sendMessage('Hello assistant');

    expect(busyTransitions, isNotEmpty);
    expect(busyTransitions.first, isTrue);
    expect(busyTransitions.skip(1), everyElement(isTrue));

    await _waitFor(container, (_) => engine.prompts.length == 2);
    engine.emit('Hi.');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);
    subscription.close();
  });

  test(
    'clarificationFollowUpReusesPendingIntentAndAppliesCorrections',
    () async {
      final engine = _ControllableEngine()
        ..intentResponse = _intentJson(
          category: 'ambiguous',
          outcome: 'Create a reminder',
          actions: const ['Create a reminder'],
          capabilities: const ['create_reminder'],
          missing: const ['time'],
          clarificationNeeded: true,
        );
      final container = buildContainer(engine);
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('Remind me to call Alex.');
      await _pump();
      engine.emit('What time should I remind you?');
      await engine.finish();
      await _waitFor(container, (state) => !state.isGenerating);
      expect(container.read(chatControllerProvider).pendingIntent, isNotNull);

      engine.intentResponse = _intentJson(
        category: 'ambiguous',
        outcome: 'Create a reminder for Alex at 7 PM',
        actions: const ['Create a reminder'],
        parameters: const {'time': '7 PM'},
        capabilities: const ['create_reminder'],
        missing: const ['date'],
        clarificationNeeded: true,
        executable: false,
      );
      await controller.sendMessage('Actually, at 7 PM.');
      await _pump();
      engine.emit('Which date?');
      await engine.finish();
      await _waitFor(container, (state) => !state.isGenerating);

      final intentPrompts = engine.prompts
          .where(
            (prompt) =>
                prompt.contains("You are LatentSpace's intent interpreter"),
          )
          .toList();
      expect(intentPrompts, hasLength(2));
      expect(intentPrompts.last, contains('"outcome":"Create a reminder"'));
      expect(
        container
            .read(chatControllerProvider)
            .pendingIntent!
            .parameters['time'],
        '7 PM',
      );
    },
  );

  test('changedActionReplacesPendingIntentCapability', () async {
    final engine = _ControllableEngine()
      ..intentResponse = _intentJson(
        category: 'ambiguous',
        outcome: 'Create a reminder',
        actions: const ['Create a reminder'],
        capabilities: const ['create_reminder'],
        missing: const ['time'],
        clarificationNeeded: true,
      );
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Remind me to call Alex.');
    await _waitFor(container, (_) => engine.prompts.length == 2);
    engine.emit('What time should I remind you?');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);

    engine.intentResponse = _intentJson(
      category: 'ambiguous',
      outcome: 'Create a note instead',
      actions: const ['Create a note'],
      capabilities: const ['create_note'],
      missing: const ['content'],
      clarificationNeeded: true,
      executable: false,
    );
    await controller.sendMessage('Actually, make that a note instead.');
    await _waitFor(container, (_) => engine.prompts.length == 4);
    engine.emit('What should the note contain?');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);

    final pending = container.read(chatControllerProvider).pendingIntent!;
    expect(pending.actions, ['Create a note']);
    expect(pending.capabilities, ['create_note']);
    expect(pending.missing, ['content']);
  });

  test('switchingConversationClearsPendingIntent', () async {
    final engine = _ControllableEngine()
      ..intentResponse = _intentJson(
        category: 'ambiguous',
        outcome: 'Create a reminder',
        actions: const ['Create a reminder'],
        capabilities: const ['create_reminder'],
        missing: const ['time'],
        clarificationNeeded: true,
      );
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Remind me to call Alex.');
    await _pump();
    engine.emit('What time?');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);
    expect(container.read(chatControllerProvider).pendingIntent, isNotNull);

    final other = await container
        .read(conversationManagerProvider)
        .createConversation(title: 'Other chat');
    expect(controller.openConversation(other.id), isTrue);

    expect(container.read(chatControllerProvider).pendingIntent, isNull);
  });

  test('malformed intent output fails safe to normal chat', () async {
    final engine = _ControllableEngine();
    engine.intentResponse = 'not json';
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Hello assistant');
    await _pump();

    expect(engine.prompts, hasLength(2));
    engine.emit('Safe fallback');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);

    final state = container.read(chatControllerProvider);
    expect(state.pendingIntent, isNotNull);
    expect(state.pendingIntent!.executionAuthorized, isFalse);
  });

  test('cancelChat stops generation and marks the message cancelled', () async {
    final engine = _ControllableEngine();
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Hello assistant');
    await _pump();
    engine.emit('partial answer');
    await _pump();

    await controller.cancelChat();
    await _waitFor(container, (state) => !state.isGenerating);

    expect(engine.cancelCalled, isTrue);
    final state = container.read(chatControllerProvider);
    expect(state.streamingContent, isNull);
    expect(state.messages.last.status, ConversationMessageStatus.cancelled);
    expect(state.messages.last.content, contains('partial answer'));
  });

  test('openConversation loads persisted messages', () async {
    final engine = _ControllableEngine();
    final container = buildContainer(engine);
    final manager = container.read(conversationManagerProvider);
    final conversation = await manager.createConversation(title: 'Stored chat');
    await manager.saveUserMessage(conversation.id, 'Stored hello');

    final controller = container.read(chatControllerProvider.notifier);
    expect(controller.openConversation(conversation.id), isTrue);
    await _waitFor(
      container,
      (state) => !state.isLoadingConversation && state.messages.isNotEmpty,
    );

    final state = container.read(chatControllerProvider);
    expect(state.conversationId, conversation.id);
    expect(state.title, 'Stored chat');
    expect(state.messages.single.content, 'Stored hello');
  });

  test('startNewConversation clears the active conversation', () async {
    final engine = _ControllableEngine();
    final container = buildContainer(engine);
    final manager = container.read(conversationManagerProvider);
    final conversation = await manager.createConversation(title: 'Old chat');

    final controller = container.read(chatControllerProvider.notifier);
    controller.openConversation(conversation.id);
    await _waitFor(container, (state) => state.conversationId != null);

    controller.startNewConversation();
    final state = container.read(chatControllerProvider);
    expect(state.conversationId, isNull);
    expect(state.messages, isEmpty);
  });

  test(
    'startNewConversationForAssistant clears an idle conversation',
    () async {
      final engine = _ControllableEngine();
      final container = buildContainer(engine);
      final manager = container.read(conversationManagerProvider);
      final conversation = await manager.createConversation(title: 'Old chat');

      final controller = container.read(chatControllerProvider.notifier);
      controller.openConversation(conversation.id);
      await _waitFor(container, (state) => state.conversationId != null);

      expect(controller.startNewConversationForAssistant(), isTrue);

      final state = container.read(chatControllerProvider);
      expect(state.conversationId, isNull);
      expect(state.messages, isEmpty);
      expect(state.errorMessage, isNull);
    },
  );

  test('startNewConversationForAssistant keeps an in-flight reply', () async {
    final engine = _ControllableEngine();
    final container = buildContainer(engine);
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Hello assistant');
    await _pump();
    final before = container.read(chatControllerProvider);
    expect(before.isGenerating, isTrue);
    expect(before.conversationId, isNotNull);

    // Opening the assistant again must not throw away work in progress, and it
    // must not report an error either.
    expect(controller.startNewConversationForAssistant(), isFalse);

    final after = container.read(chatControllerProvider);
    expect(after.conversationId, before.conversationId);
    expect(after.isGenerating, isTrue);
    expect(after.messages, isNotEmpty);
    expect(after.errorMessage, isNull);

    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);
  });
}

String _intentJson({
  String category = 'action',
  String outcome = 'Create a reminder',
  List<String> actions = const ['Create a reminder'],
  Map<String, Object?> entities = const {},
  Map<String, Object?> parameters = const {},
  List<String> missing = const [],
  List<String> capabilities = const ['create_reminder'],
  bool clarificationNeeded = false,
  bool executable = true,
  bool negativeOrRejected = false,
}) {
  return jsonEncode({
    'category': category,
    'outcome': outcome,
    'actions': actions,
    'entities': entities,
    'parameters': parameters,
    'missing': missing,
    'confidence': 0.9,
    'references': <String>[],
    'capabilities': capabilities,
    'clarification_needed': clarificationNeeded,
    'execution_authorized': executable,
    'negative_or_rejected': negativeOrRejected,
  });
}
