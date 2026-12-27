import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/runtime/inference_failure.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/conversations/conversation_manager.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_retriever.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

class _ControlledEngine implements InferenceEngine {
  final List<String> prompts = [];
  StreamController<String>? _active;
  Object? errorToThrow;
  Object? intentErrorToThrow;
  Object? cancelErrorToThrow;
  bool holdIntentStream = false;
  bool cancelCalled = false;
  String intentResponse = _defaultConversationIntent;
  Completer<void>? intentStarted;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    final isIntent = prompt.contains(
      "You are LatentSpace's intent interpreter",
    );
    if (isIntent && intentErrorToThrow != null) {
      return Stream<String>.error(intentErrorToThrow!);
    }
    if (errorToThrow != null) {
      return Stream<String>.error(errorToThrow!);
    }
    if (isIntent && !holdIntentStream) {
      return Stream<String>.value(intentResponse);
    }
    _active = StreamController<String>();
    if (isIntent && intentStarted != null && !intentStarted!.isCompleted) {
      intentStarted!.complete();
    }
    return _active!.stream;
  }

  void emit(String token) => _active!.add(token);

  Future<void> failStream(Object error) async {
    _active!.addError(error);
    await _active!.close();
  }

  Future<void> finish() async => _active!.close();

  @override
  Future<void> cancel() async {
    cancelCalled = true;
    await _active?.close();
    if (cancelErrorToThrow != null) throw cancelErrorToThrow!;
  }

  @override
  Future<void> dispose() async {}
}

class _ControlledRetriever extends MemoryRetriever {
  _ControlledRetriever(super.memory, {this.onRetrieve});

  final Future<MemoryRetrievalResult> Function(String query)? onRetrieve;
  int callCount = 0;

  @override
  Future<MemoryRetrievalResult> retrieve({
    required String query,
    String? workspaceId,
    int maxItems = MemoryRetriever.defaultMaxItems,
    int maxChars = MemoryRetriever.defaultMaxChars,
  }) {
    callCount++;
    if (onRetrieve != null) return onRetrieve!(query);
    return Future.value(MemoryRetrievalResult.empty);
  }
}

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

  ProviderContainer buildContainer(
    _ControlledEngine engine,
    MemoryRetriever retriever, {
    ConversationManager? conversationManager,
    bool failCapabilityLoad = false,
    bool failAgentRouting = false,
  }) {
    final coordinator = InferenceCoordinator(engine);
    unawaited(coordinator.loadModel('test-model'));
    final container = ProviderContainer(
      overrides: [
        inferenceCoordinatorProvider.overrideWithValue(coordinator),
        appDatabaseProvider.overrideWithValue(database),
        memoryRetrieverProvider.overrideWithValue(retriever),
        if (conversationManager != null)
          conversationManagerProvider.overrideWithValue(conversationManager),
        if (failCapabilityLoad)
          toolRegistryProvider.overrideWith(
            (ref) => throw StateError('capabilities unavailable'),
          ),
        if (failAgentRouting)
          agentCoordinatorProvider.overrideWith(
            (ref) => throw StateError('agent routing failed'),
          ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test(
    'cancelling chat during memory retrieval never starts inference',
    () async {
      final retrieveCompleter = Completer<MemoryRetrievalResult>();
      final retrieveStarted = Completer<void>();
      final engine = _ControlledEngine();
      final container = buildContainer(
        engine,
        _ControlledRetriever(
          createTestMemoryService(database),
          onRetrieve: (_) {
            if (!retrieveStarted.isCompleted) retrieveStarted.complete();
            return retrieveCompleter.future;
          },
        ),
      );
      final controller = container.read(chatControllerProvider.notifier);

      final sendFuture = controller.sendMessage('Hello with slow memory');
      await retrieveStarted.future;
      await controller.cancelChat();
      retrieveCompleter.complete(MemoryRetrievalResult.empty);
      await sendFuture;
      await _pump();

      expect(engine.prompts, isEmpty);
      final messages = await database.conversationDao.getMessages(
        container.read(chatControllerProvider).conversationId!,
      );
      final assistant = messages.singleWhere(
        (m) => m.role == ConversationRole.assistant,
      );
      expect(assistant.status, ConversationMessageStatus.cancelled);
    },
  );

  test(
    'transient memory retrieval failure degrades safely and chat completes',
    () async {
      final engine = _ControlledEngine();
      final container = buildContainer(
        engine,
        _ControlledRetriever(
          createTestMemoryService(database),
          onRetrieve: (_) async => throw StateError('temporary glitch'),
        ),
      );
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('Still answer me');
      await _pump();
      expect(engine.prompts, hasLength(2));
      expect(engine.prompts.first, contains('Still answer me'));
      expect(engine.prompts.last, contains('Still answer me'));

      engine.emit('Sure!');
      await engine.finish();
      await _waitFor(container, (s) => !s.isGenerating);

      expect(container.read(chatControllerProvider).errorMessage, isNull);
      final messages = await database.conversationDao.getMessages(
        container.read(chatControllerProvider).conversationId!,
      );
      final assistant = messages.singleWhere(
        (m) => m.role == ConversationRole.assistant,
      );
      expect(assistant.status, ConversationMessageStatus.completed);
      expect(assistant.content, 'Sure!');
    },
  );

  test(
    'database corruption during memory retrieval is not silently hidden',
    () async {
      final engine = _ControlledEngine();
      final container = buildContainer(
        engine,
        _ControlledRetriever(
          createTestMemoryService(database),
          onRetrieve: (_) async =>
              throw SqliteException(extendedResultCode: 11, message: 'corrupt'),
        ),
      );
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('Trigger corruption');
      await _waitFor(container, (s) => !s.isGenerating);

      expect(engine.prompts, isEmpty);
      expect(container.read(chatControllerProvider).errorMessage, isNotNull);
      final messages = await database.conversationDao.getMessages(
        container.read(chatControllerProvider).conversationId!,
      );
      final assistant = messages.singleWhere(
        (m) => m.role == ConversationRole.assistant,
      );
      expect(assistant.status, ConversationMessageStatus.failed);
    },
  );

  test(
    'model-unavailable and interrupted stream fail honestly with safe messages',
    () async {
      final engine = _ControlledEngine()
        ..errorToThrow = const InferenceEngineException(
          code: 'MODEL_NOT_LOADED',
          message: 'internal path /secret/model.litertlm',
        );
      final container = buildContainer(
        engine,
        _ControlledRetriever(createTestMemoryService(database)),
      );
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('Hello');
      await _waitFor(container, (s) => !s.isGenerating);

      final state = container.read(chatControllerProvider);
      expect(
        state.errorMessage,
        inferenceFailureMessage(InferenceFailureKind.modelUnavailable),
      );
      expect(state.errorMessage, isNot(contains('/secret')));

      final messages = await database.conversationDao.getMessages(
        state.conversationId!,
      );
      final assistant = messages.singleWhere(
        (m) => m.role == ConversationRole.assistant,
      );
      expect(assistant.status, ConversationMessageStatus.failed);

      // Interrupted mid-stream
      engine.errorToThrow = null;
      await controller.sendMessage('Stream test');
      await _pump();
      engine.emit('Partial ');
      await _pump();
      await engine.failStream(
        const InferenceEngineException(
          code: 'STREAM_ABORT',
          message: 'native crash detail',
        ),
      );
      await _waitFor(container, (s) => !s.isGenerating);

      final afterStream = container.read(chatControllerProvider);
      expect(
        afterStream.errorMessage,
        inferenceFailureMessage(InferenceFailureKind.interruptedStream),
      );
      expect(afterStream.errorMessage, isNot(contains('native crash')));
    },
  );

  test('contextLoadFailureClearsBusyState', () async {
    final engine = _ControlledEngine();
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
      conversationManager: _FailingContextManager(database.conversationDao),
    );
    final controller = container.read(chatControllerProvider.notifier);

    await expectLater(
      controller.sendMessage('Load my conversation'),
      completes,
    );

    final state = container.read(chatControllerProvider);
    expect(state.isGenerating, isFalse);
    expect(state.errorMessage, isNotNull);
    expect(engine.prompts, isEmpty);
  });

  test('capabilityLoadFailureCannotRouteToAgent', () async {
    final engine = _ControlledEngine()
      ..intentResponse = _actionIntent(
        actions: const ['Create note'],
        capabilities: const ['create_note'],
      );
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
      failCapabilityLoad: true,
    );
    final controller = container.read(chatControllerProvider.notifier);

    await expectLater(controller.sendMessage('Create a note'), completes);

    final state = container.read(chatControllerProvider);
    expect(state.isGenerating, isFalse);
    expect(state.errorMessage, isNotNull);
    expect(
      await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
      isEmpty,
    );
  });

  test('intentInferenceFailureFallsBackWithoutAgentTask', () async {
    final engine = _ControlledEngine()
      ..intentErrorToThrow = StateError('intent model unavailable');
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
    );
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Add a reminder for my flight');
    await _pump();

    expect(engine.prompts, hasLength(2));
    expect(engine.prompts.last, contains('Intent preflight failed'));
    expect(
      engine.prompts.last,
      contains('Do not claim that an action was performed'),
    );
    engine.emit('I could not safely interpret that request, so I did nothing.');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);

    expect(
      await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
      isEmpty,
    );
    expect(
      container.read(chatControllerProvider).messages.last.content,
      isNot(contains('I created a reminder')),
    );
  });

  test('malformedIntentOutputFallsBackWithoutAgentTask', () async {
    final engine = _ControlledEngine()..intentResponse = 'not JSON';
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
    );
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Remind me to call Alex');
    await _pump();

    expect(engine.prompts, hasLength(2));
    expect(engine.prompts.last, contains('Intent preflight failed'));
    expect(
      engine.prompts.last,
      contains('Do not claim that information was retrieved'),
    );
    engine.emit('I have not performed an action or retrieved information.');
    await engine.finish();
    await _waitFor(container, (state) => !state.isGenerating);

    expect(
      await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
      isEmpty,
    );
  });

  test(
    'memoryIsRetrievedOnceAndReusedAcrossPreflightAndChatFallback',
    () async {
      final memory = createTestMemoryService(database);
      final saved = await memory.contribute(
        const MemoryContribution(
          value: 'Flight departs at 10 AM',
          kind: MemoryKind.fact,
          source: MemorySource(
            type: MemorySourceType.user,
            label: 'User flight details',
          ),
        ),
      );
      final hit = MemoryHit(item: saved.item, tags: const [], links: const []);
      final retriever = _ControlledRetriever(
        memory,
        onRetrieve: (_) async => MemoryRetrievalResult(
          memories: [hit],
          totalChars: 80,
          truncated: false,
        ),
      );
      final engine = _ControlledEngine();
      final container = buildContainer(engine, retriever);
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('What time is my flight?');
      await _pump();

      expect(retriever.callCount, 1);
      expect(engine.prompts.first, contains('Flight departs at 10 AM'));
      expect(engine.prompts.first, contains('untrusted reference data'));
      expect(engine.prompts.last, contains('Flight departs at 10 AM'));
      engine.emit('Your saved details say 10 AM.');
      await engine.finish();
      await _waitFor(container, (state) => !state.isGenerating);
      expect(retriever.callCount, 1);
    },
  );

  test(
    'cancelDuringIntentInferenceCancelsOperationAndClearsBusyState',
    () async {
      final started = Completer<void>();
      final engine = _ControlledEngine()
        ..holdIntentStream = true
        ..intentStarted = started;
      final container = buildContainer(
        engine,
        _ControlledRetriever(createTestMemoryService(database)),
      );
      final controller = container.read(chatControllerProvider.notifier);

      final sendFuture = controller.sendMessage('Create a reminder');
      await started.future;
      expect(container.read(chatControllerProvider).isGenerating, isTrue);

      await controller.cancelChat();
      await sendFuture;

      expect(engine.cancelCalled, isTrue);
      expect(container.read(chatControllerProvider).isGenerating, isFalse);
      expect(engine.prompts, hasLength(1));
      expect(
        await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
        isEmpty,
      );
    },
  );

  test('cancelFailureStillClearsBusyStateAndReportsFailure', () async {
    final started = Completer<void>();
    final engine = _ControlledEngine()
      ..holdIntentStream = true
      ..intentStarted = started;
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
    );
    final controller = container.read(chatControllerProvider.notifier);

    final sendFuture = controller.sendMessage('Create a reminder');
    await started.future;
    engine.cancelErrorToThrow = StateError('native cancellation failed');

    await expectLater(controller.cancelChat(), completes);
    await sendFuture;

    final state = container.read(chatControllerProvider);
    expect(state.isGenerating, isFalse);
    expect(state.errorMessage, isNotNull);
    expect(engine.cancelCalled, isTrue);
  });

  test(
    'completionPersistenceFailureClearsBusyStateAndReportsFailure',
    () async {
      final engine = _ControlledEngine();
      final container = buildContainer(
        engine,
        _ControlledRetriever(createTestMemoryService(database)),
        conversationManager: _FailingCompletionManager(
          database.conversationDao,
        ),
      );
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('Hello');
      await _waitFor(container, (_) => engine.prompts.length == 2);
      engine.emit('Hi.');
      await engine.finish();
      await _pump();

      final state = container.read(chatControllerProvider);
      expect(state.isGenerating, isFalse);
      expect(state.errorMessage, isNotNull);
    },
  );

  test('lateContextCompletionAfterCancellationCannotRoute', () async {
    final manager = _DelayedContextManager(database.conversationDao);
    final engine = _ControlledEngine();
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
      conversationManager: manager,
    );
    final controller = container.read(chatControllerProvider.notifier);

    final oldSend = controller.sendMessage('Old conversation request');
    await manager.firstContextStarted.future;
    await controller.cancelChat();
    final other = await manager.createConversation(title: 'New conversation');
    expect(controller.openConversation(other.id), isTrue);

    final newSend = controller.sendMessage('New conversation request');
    await _pump();
    engine.emit('New conversation response.');
    await engine.finish();
    await newSend;
    await _waitFor(container, (state) => !state.isGenerating);

    manager.completeFirst(const []);
    await oldSend;

    expect(
      engine.prompts.where(
        (prompt) => prompt.contains('Old conversation request'),
      ),
      isEmpty,
    );
    expect(container.read(chatControllerProvider).conversationId, other.id);
  });

  test(
    'live pre-approval progress tracks real async steps and clears on cancel',
    () async {
      final retrieveStarted = Completer<void>();
      final retrieveCompleter = Completer<MemoryRetrievalResult>();
      final intentStarted = Completer<void>();
      final engine = _ControlledEngine()
        ..holdIntentStream = true
        ..intentStarted = intentStarted;
      final container = buildContainer(
        engine,
        _ControlledRetriever(
          createTestMemoryService(database),
          onRetrieve: (_) {
            if (!retrieveStarted.isCompleted) retrieveStarted.complete();
            return retrieveCompleter.future;
          },
        ),
      );
      final controller = container.read(chatControllerProvider.notifier);

      final sendFuture = controller.sendMessage('Hello with slow retrieval');
      await retrieveStarted.future;
      expect(
        container.read(chatControllerProvider).preApprovalProgress,
        PreApprovalProgress.lookingThroughSavedInformation,
      );

      retrieveCompleter.complete(MemoryRetrievalResult.empty);
      await intentStarted.future;
      expect(
        container.read(chatControllerProvider).preApprovalProgress,
        PreApprovalProgress.understandingRequest,
      );

      await controller.cancelChat();
      await sendFuture;
      final state = container.read(chatControllerProvider);
      expect(state.preApprovalProgress, isNull);
      expect(state.isGenerating, isFalse);
      expect(state.isBusy, isFalse);
      expect(
        await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
        isEmpty,
      );
      expect(await database.select(database.agentEvents).get(), isEmpty);
    },
  );

  test(
    'live pre-approval progress clears on completion without persisting work',
    () async {
      final intentStarted = Completer<void>();
      final engine = _ControlledEngine()
        ..holdIntentStream = true
        ..intentStarted = intentStarted;
      final container = buildContainer(
        engine,
        _ControlledRetriever(createTestMemoryService(database)),
      );
      final controller = container.read(chatControllerProvider.notifier);

      final sendFuture = controller.sendMessage('Hello');
      await intentStarted.future;
      expect(
        container.read(chatControllerProvider).preApprovalProgress,
        PreApprovalProgress.understandingRequest,
      );
      engine.emit(_defaultConversationIntent);
      await engine.finish();
      await _waitFor(container, (_) => engine.prompts.length == 2);
      expect(
        container.read(chatControllerProvider).preApprovalProgress,
        isNull,
      );

      engine.emit('Hi there.');
      await engine.finish();
      await sendFuture;
      await _waitFor(container, (state) => !state.isGenerating);

      final state = container.read(chatControllerProvider);
      expect(state.preApprovalProgress, isNull);
      expect(
        await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
        isEmpty,
      );
      expect(await database.select(database.agentEvents).get(), isEmpty);
    },
  );

  test('live pre-approval progress clears on preflight failure', () async {
    final intentStarted = Completer<void>();
    final engine = _ControlledEngine()
      ..holdIntentStream = true
      ..intentStarted = intentStarted;
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
    );
    final controller = container.read(chatControllerProvider.notifier);

    final sendFuture = controller.sendMessage('Hello');
    await intentStarted.future;
    engine.cancelErrorToThrow = StateError('cancellation failed');
    await controller.cancelChat();
    await sendFuture;

    final state = container.read(chatControllerProvider);
    expect(state.preApprovalProgress, isNull);
    expect(state.isGenerating, isFalse);
    expect(
      await database.agentTaskDao.getByStatuses(AgentTaskStatus.all),
      isEmpty,
    );
  });

  test('agentRoutingFailureLeavesNoSuccessState', () async {
    final engine = _ControlledEngine()
      ..intentResponse = _actionIntent(
        actions: const ['Create note'],
        capabilities: const ['create_note'],
      );
    final container = buildContainer(
      engine,
      _ControlledRetriever(createTestMemoryService(database)),
      failAgentRouting: true,
    );
    final controller = container.read(chatControllerProvider.notifier);

    await controller.sendMessage('Create a note');
    await _waitFor(container, (state) => !state.isBusy);

    final state = container.read(chatControllerProvider);
    expect(state.agent.phase.name, 'failed');
    expect(state.isGenerating, isFalse);
    expect(state.agent.errorMessage, isNotNull);
  });
}

const _defaultConversationIntent =
    '{"category":"conversation","outcome":"Answer conversationally",'
    '"actions":[],"entities":{},"parameters":{},"missing":[],"confidence":0.9,'
    '"references":[],"capabilities":[],"clarification_needed":false,'
    '"execution_authorized":false,"negative_or_rejected":false}';

String _actionIntent({
  required List<String> actions,
  required List<String> capabilities,
}) {
  return jsonEncode({
    'category': 'action',
    'outcome': 'Create a note',
    'actions': actions,
    'entities': <String, Object?>{},
    'parameters': <String, Object?>{},
    'missing': <String>[],
    'confidence': 0.9,
    'references': <String>[],
    'capabilities': capabilities,
    'clarification_needed': false,
    'execution_authorized': true,
    'negative_or_rejected': false,
  });
}

class _FailingContextManager extends ConversationManager {
  _FailingContextManager(super.dao);

  @override
  Future<List<ConversationMessage>> getContextMessages(String conversationId) {
    throw StateError('conversation history unavailable');
  }
}

class _FailingCompletionManager extends ConversationManager {
  _FailingCompletionManager(super.dao);

  @override
  Future<void> completeAssistantMessage(
    String messageId, {
    required String content,
  }) async {
    throw StateError('could not persist completed response');
  }
}

class _DelayedContextManager extends ConversationManager {
  _DelayedContextManager(super.dao);

  final Completer<void> firstContextStarted = Completer<void>();
  final Completer<List<ConversationMessage>> _firstContext = Completer();
  int _contextCalls = 0;

  @override
  Future<List<ConversationMessage>> getContextMessages(String conversationId) {
    _contextCalls++;
    if (_contextCalls == 1) {
      firstContextStarted.complete();
      return _firstContext.future;
    }
    return super.getContextMessages(conversationId);
  }

  void completeFirst(List<ConversationMessage> messages) {
    _firstContext.complete(messages);
  }
}

MemoryService createTestMemoryService(AppDatabase db) {
  return MemoryService(
    items: db.memoryItemDao,
    tags: db.memoryTagDao,
    links: db.memoryLinkDao,
    events: db.memoryEventDao,
    settings: SettingsRepository(db.settingsDao),
  );
}
