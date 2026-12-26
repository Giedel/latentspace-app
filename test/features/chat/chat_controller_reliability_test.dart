import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_failure.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_controller.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_state.dart';
import 'package:latentspace/core/conversations/conversation_status.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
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
  bool cancelCalled = false;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    if (errorToThrow != null) {
      return Stream<String>.error(errorToThrow!);
    }
    _active = StreamController<String>();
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
    MemoryRetriever retriever,
  ) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        memoryRetrieverProvider.overrideWithValue(retriever),
      ],
    );
    container.read(modelRuntimeControllerProvider.notifier).state =
        const ModelRuntimeState(status: ModelRuntimeStatus.ready);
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
    'keeps chat requests unpersisted while the model is not ready',
    () async {
      final engine = _ControlledEngine();
      final container = buildContainer(
        engine,
        _ControlledRetriever(createTestMemoryService(database)),
      );
      container.read(modelRuntimeControllerProvider.notifier).state =
          const ModelRuntimeState(status: ModelRuntimeStatus.loading);
      final controller = container.read(chatControllerProvider.notifier);

      await controller.sendMessage('Keep this message for later');

      expect(engine.prompts, isEmpty);
      expect(container.read(chatControllerProvider).conversationId, isNull);
      expect(
        container.read(chatControllerProvider).errorMessage,
        contains('still loading'),
      );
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
      expect(engine.prompts, hasLength(1));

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
