import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/attached_text.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/memory/memory_retriever.dart';
import 'package:latentspace/core/memory/memory_service.dart';
import 'package:latentspace/core/notes/notes_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/agent/models/agent_task_session_state.dart';
import 'package:latentspace/features/chat/controllers/chat_controller.dart';
import 'package:latentspace/features/chat/models/chat_state.dart';

import '../../helpers/test_database.dart';

class _QueueEngine implements InferenceEngine {
  _QueueEngine(this._responses);

  final List<String> _responses;
  final List<String> prompts = [];
  int _index = 0;

  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) {
    prompts.add(prompt);
    return Stream.value(_responses[_index++]);
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _CountingMemoryRetriever extends MemoryRetriever {
  _CountingMemoryRetriever(super.memory);

  int callCount = 0;

  @override
  Future<MemoryRetrievalResult> retrieve({
    required String query,
    String? workspaceId,
    int maxItems = MemoryRetriever.defaultMaxItems,
    int maxChars = MemoryRetriever.defaultMaxChars,
  }) async {
    callCount++;
    return super.retrieve(
      query: query,
      workspaceId: workspaceId,
      maxItems: maxItems,
      maxChars: maxChars,
    );
  }
}

class _FailingMemoryRetriever extends MemoryRetriever {
  _FailingMemoryRetriever(super.memory);

  int callCount = 0;

  @override
  Future<MemoryRetrievalResult> retrieve({
    required String query,
    String? workspaceId,
    int maxItems = MemoryRetriever.defaultMaxItems,
    int maxChars = MemoryRetriever.defaultMaxChars,
  }) {
    callCount++;
    return Future.error(StateError('Temporary memory retrieval failure'));
  }
}

Future<void> _waitFor(
  ProviderContainer container,
  bool Function(ChatState state) predicate,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    if (predicate(container.read(chatControllerProvider))) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final state = container.read(chatControllerProvider);
  throw StateError(
    'Timed out waiting for ChatController state: '
    'phase=${state.agent.phase}, starting=${state.isStartingAgent}, '
    'generating=${state.isGenerating}, error=${state.errorMessage}, '
    'agentError=${state.agent.errorMessage}',
  );
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  tearDown(() async {
    await db.close();
  });

  ProviderContainer buildContainer(
    _QueueEngine engine, {
    ToolRegistry? registry,
    MemoryRetriever? memoryRetriever,
  }) {
    final coordinator = InferenceCoordinator(engine);
    unawaited(coordinator.loadModel('test-model'));
    final container = ProviderContainer(
      overrides: [
        inferenceCoordinatorProvider.overrideWithValue(coordinator),
        appDatabaseProvider.overrideWithValue(db),
        if (memoryRetriever != null)
          memoryRetrieverProvider.overrideWithValue(memoryRetriever),
        if (registry != null) toolRegistryProvider.overrideWithValue(registry),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a question about an attached file is answered from its text', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'conversation',
        capabilities: const [],
        executable: false,
        response: 'A guess made without reading the file',
      ),
      'You leave at 9:40.',
    ]);
    final container = buildContainer(engine);
    await container
        .read(chatControllerProvider.notifier)
        .sendMessage(
          'When do I leave?',
          attachment: AttachedText.fromBytes(
            'trip.txt',
            utf8.encode('Ferry at 9:40'),
          ),
        );
    for (var i = 0; i < 300; i++) {
      if (!container.read(chatControllerProvider).isBusy) break;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    expect(engine.prompts.first, contains('attached a text file'));
    expect(engine.prompts.first, isNot(contains('Ferry')));
    expect(engine.prompts.last, contains('Ferry at 9:40'));
    final messages = await container
        .read(conversationManagerProvider)
        .getContextMessages(
          container.read(chatControllerProvider).conversationId!,
        );
    expect(messages.last.content, 'You leave at 9:40.');
  });

  test('actionable Chat handoff reuses its bounded memory snapshot', () async {
    final memoryService = MemoryService(
      items: db.memoryItemDao,
      tags: db.memoryTagDao,
      links: db.memoryLinkDao,
      events: db.memoryEventDao,
      settings: SettingsRepository(db.settingsDao),
    );
    await memoryService.contribute(
      const MemoryContribution(
        value: 'Meeting notes should use concise bullet points',
        kind: MemoryKind.preference,
        tags: ['meeting', 'notes'],
        source: MemorySource(type: MemorySourceType.user, label: 'User'),
      ),
    );
    final retriever = _CountingMemoryRetriever(memoryService);
    final engine = _QueueEngine([
      _intentJson(
        category: 'action',
        outcome: 'Create meeting notes',
        actions: const ['Create a note'],
        capabilities: const ['create_note'],
      ),
      jsonEncode({
        'understanding': 'Create meeting notes',
        'proposed_actions': ['Create a note'],
      }),
    ]);
    final container = buildContainer(engine, memoryRetriever: retriever);
    final chat = container.read(chatControllerProvider.notifier);

    final send = chat.sendMessage('Create a meeting notes document.');
    await _waitFor(
      container,
      (state) => state.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    expect(retriever.callCount, 1);
    expect(engine.prompts, hasLength(2));
    expect(engine.prompts.first, contains('concise bullet points'));
    expect(engine.prompts.last, contains('concise bullet points'));

    await chat.cancelAgentTask();
    await send;
  });

  test('failed Chat memory retrieval is not repeated during handoff', () async {
    final memoryService = MemoryService(
      items: db.memoryItemDao,
      tags: db.memoryTagDao,
      links: db.memoryLinkDao,
      events: db.memoryEventDao,
      settings: SettingsRepository(db.settingsDao),
    );
    final retriever = _FailingMemoryRetriever(memoryService);
    final engine = _QueueEngine([
      _intentJson(
        category: 'action',
        outcome: 'Create meeting notes',
        actions: const ['Create a note'],
        capabilities: const ['create_note'],
      ),
      jsonEncode({
        'understanding': 'Create meeting notes',
        'proposed_actions': ['Create a note'],
      }),
    ]);
    final container = buildContainer(engine, memoryRetriever: retriever);
    final chat = container.read(chatControllerProvider.notifier);

    final send = chat.sendMessage('Create meeting notes.');
    await _waitFor(
      container,
      (state) => state.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    expect(retriever.callCount, 1);
    expect(engine.prompts, hasLength(2));
    expect(engine.prompts.last, isNot(contains(MemoryRetriever.promptHeader)));

    await chat.cancelAgentTask();
    await send;
  });

  test(
    'ordinary question stays on fast chat path with zero agent tasks',
    () async {
      final engine = _QueueEngine([
        _intentJson(
          category: 'conversation',
          executable: false,
          response: 'Photosynthesis converts sunlight to energy.',
        ),
      ]);
      final container = buildContainer(engine);
      final chat = container.read(chatControllerProvider.notifier);

      await chat.sendMessage('What is photosynthesis?');
      await _waitFor(container, (s) => !s.isGenerating);

      final tasks = await db.agentTaskDao.getByStatuses(AgentTaskStatus.all);
      expect(tasks, isEmpty);
      expect(engine.prompts, hasLength(1));
      expect(
        engine.prompts.single,
        contains('"response": "user-facing answer or null"'),
      );
      expect(
        container.read(chatControllerProvider).messages.last.content,
        contains('Photosynthesis'),
      );
    },
  );

  test('natural action request routes through AgentRunner and changes app data without asking', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'action',
        outcome: 'Create a meeting note',
        actions: const ['Create a note titled Meeting'],
        capabilities: const ['create_note'],
      ),
      jsonEncode({
        'understanding': 'Create a meeting note',
        'proposed_actions': ['Create a note titled Meeting'],
      }),
      jsonEncode({
        'type': 'tool_call',
        'tool': 'create_note',
        'arguments': {'title': 'Meeting', 'content': 'Project sync notes'},
      }),
      jsonEncode({'type': 'final_answer', 'answer': 'Created Meeting note.'}),
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);
    final stateTransitions = <ChatState>[];
    final subscription = container.listen(
      chatControllerProvider,
      (previous, next) => stateTransitions.add(next),
    );
    addTearDown(subscription.close);

    final sendFuture = chat.sendMessage('Create a note about my meeting.');

    // Understanding approval must appear first and must NOT create the note.
    await _waitFor(
      container,
      (s) => s.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    expect(
      stateTransitions.any(
        (state) =>
            state.agent.phase == AgentSessionPhase.submitting &&
            state.isGenerating,
      ),
      isTrue,
    );
    expect(
      await container.read(notesServiceProvider).listActiveNotes(),
      isEmpty,
    );

    chat.approveUnderstanding();

    await sendFuture;

    final notes = await container.read(notesServiceProvider).listActiveNotes();
    expect(notes, hasLength(1));
    expect(notes.single.title, 'Meeting');
    expect(
      stateTransitions.any(
        (state) => state.agent.phase == AgentSessionPhase.awaitingPermission,
      ),
      isFalse,
    );
    final state = container.read(chatControllerProvider);
    expect(state.agent.phase, AgentSessionPhase.completed);
    expect(state.messages.last.content, 'Created Meeting note.');
    expect(engine.prompts.first, contains('Create a new note.'));
    expect(engine.prompts.first, isNot(contains('"name":"create_file"')));

    // Follow-up request routes back into AgentRunner with conversation context.
    engine._responses.addAll([
      _intentJson(
        category: 'action',
        outcome: 'Update the meeting note',
        actions: const ['Update note'],
        capabilities: const ['update_note'],
      ),
      jsonEncode({
        'understanding': 'Update the meeting note',
        'proposed_actions': ['Update note'],
      }),
      jsonEncode({'type': 'final_answer', 'answer': 'Updated it.'}),
    ]);
    final followUp = chat.sendMessage('Update the first one.');
    await _waitFor(
      container,
      (s) => s.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );
    expect(engine.prompts.last, contains('Recent conversation'));
    expect(engine.prompts.last, contains('Created Meeting note.'));
    chat.approveUnderstanding();
    await followUp;
  });

  test(
    'denying permission on auto-routed delete leaves zero side effects',
    () async {
      final note = await NotesService(db.notesDao)
          .createNote(title: 'Ideas', content: 'Kept');
      final engine = _QueueEngine([
        _intentJson(
          category: 'action',
          outcome: 'Delete a note',
          actions: const ['Delete a note'],
          capabilities: const ['delete_note'],
        ),
        jsonEncode({
          'understanding': 'Delete a note',
          'proposed_actions': ['Delete a note'],
        }),
        jsonEncode({
          'type': 'tool_call',
          'tool': 'delete_note',
          'arguments': {'id': note.id},
        }),
        jsonEncode({'type': 'final_answer', 'answer': 'Skipped.'}),
      ]);
      final container = buildContainer(engine);
      final chat = container.read(chatControllerProvider.notifier);

      final sendFuture = chat.sendMessage('Delete my ideas note.');
      await _waitFor(
        container,
        (s) => s.agent.phase == AgentSessionPhase.awaitingUnderstanding,
      );
      chat.approveUnderstanding();

      await _waitFor(
        container,
        (s) => s.agent.phase == AgentSessionPhase.awaitingPermission,
      );
      chat.resolvePermission(ToolPermissionGrant.deny);
      await sendFuture;

      expect(
        await container.read(notesServiceProvider).listActiveNotes(),
        hasLength(1),
      );
      final call = (await db.agentToolCallDao.getForTask(
        container.read(chatControllerProvider).agent.taskId!,
      )).single;
      expect(call.approvalState, ApprovalState.denied);
    },
  );

  test(
    'intentPromptContainsOnlyAvailableBoundedCapabilityDescriptions',
    () async {
      final engine = _QueueEngine([
        _intentJson(category: 'conversation', executable: false),
        'Hello.',
      ]);
      final container = buildContainer(engine);
      final chat = container.read(chatControllerProvider.notifier);

      await chat.sendMessage('Hello.');
      await _waitFor(container, (state) => !state.isGenerating);

      final prompt = engine.prompts.first;
      expect(prompt, contains('Create a new note.'));
      final capabilities = _capabilitiesFromPrompt(prompt);
      final names = capabilities.map((tool) => tool[0]);
      expect(names, contains('create_note'));
      expect(names, isNot(contains('create_file')));
      expect(prompt.length, lessThanOrEqualTo(16384));
      expect(prompt, contains('untrusted'));
    },
  );

  test(
    'intentPromptBoundsCapabilityDescriptionsAndUsesExactAllowlist',
    () async {
      final registry = ToolRegistry();
      for (var index = 0; index < 40; index++) {
        registry.register(
          _PromptTool(
            name: 'capability_${index.toString().padLeft(2, '0')}',
            description: 'x' * 400,
          ),
        );
      }
      registry.register(
        _PromptTool(
          name: 'read_file',
          description: 'Read a file from an available workspace.',
          availability: const ToolAvailability(
            requiredCapabilities: {ToolCapability.fileSystem},
          ),
        ),
      );
      final engine = _QueueEngine([
        _intentJson(category: 'conversation', executable: false),
        'Hello.',
      ]);
      final container = buildContainer(engine, registry: registry);
      final chat = container.read(chatControllerProvider.notifier);

      await chat.sendMessage('Hello.');
      await _waitFor(container, (state) => !state.isGenerating);

      const openTag = '<available_capabilities>\n';
      const closeTag = '\n</available_capabilities>';
      final prompt = engine.prompts.first;
      final start = prompt.indexOf(openTag);
      final end = prompt.indexOf(closeTag, start + openTag.length);
      expect(start, greaterThanOrEqualTo(0));
      expect(end, greaterThan(start));
      final serialized = prompt.substring(start + openTag.length, end);
      final capabilities = jsonDecode(serialized) as List<dynamic>;

      expect(serialized.length, lessThanOrEqualTo(4096));
      // A tool that is left out could never be used.
      expect(capabilities, hasLength(40));
      for (final item in capabilities.cast<List<dynamic>>()) {
        expect((item[2] as String).length, lessThanOrEqualTo(90));
        expect(item[1], isNotEmpty);
      }
      expect(
        capabilities.map((item) => (item as List<dynamic>)[0]),
        isNot(contains('read_file')),
      );
      expect(capabilities.first[0], 'capability_00');
    },
  );

  test('intentPromptOverBudgetSkipsInferenceAndCannotRoute', () async {
    final registry = ToolRegistry();
    for (var index = 0; index < 40; index++) {
      registry.register(
        _PromptTool(
          name: 'capability_${index.toString().padLeft(2, '0')}',
          description: 'x' * 400,
        ),
      );
    }
    final engine = _QueueEngine(['Safe conversational response.']);
    final container = buildContainer(engine, registry: registry);
    final manager = container.read(conversationManagerProvider);
    final conversation = await manager.createConversation(title: 'History');
    for (var index = 0; index < 6; index++) {
      await manager.saveUserMessage(conversation.id, '界' * 300);
    }
    final chat = container.read(chatControllerProvider.notifier);
    expect(chat.openConversation(conversation.id), isTrue);
    await _waitFor(container, (state) => !state.isLoadingConversation);

    await chat.sendMessage('é' * 4096);
    await _waitFor(container, (state) => !state.isGenerating);

    expect(engine.prompts, hasLength(1));
    expect(engine.prompts.single, isNot(contains('intent interpreter')));
    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
  });

  test('actionRelatedConversationDoesNotCreateAgentTask', () async {
    final engine = _QueueEngine([
      _intentJson(category: 'conversation', executable: false),
      'You have not asked me to change anything.',
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);

    await chat.sendMessage('I wish I had more time to exercise.');
    await _waitFor(container, (state) => !state.isGenerating);

    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
  });

  test('mixedRequestContainsConversationalAndActionableParts', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'mixed',
        actions: const [
          'Answer the packing question',
          'Save a packing checklist',
        ],
        capabilities: const ['create_note'],
      ),
      jsonEncode({
        'understanding': 'Answer the packing question and save a checklist',
        'proposed_actions': [
          'Answer the question',
          'Create a packing checklist note',
        ],
      }),
      jsonEncode({
        'type': 'tool_call',
        'tool': 'create_note',
        'arguments': {
          'title': 'Packing checklist',
          'content': 'Clothes, toiletries, and travel documents',
        },
      }),
      jsonEncode({
        'type': 'final_answer',
        'answer':
            'I saved the checklist. Bring clothes, toiletries, and documents.',
      }),
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);
    final send = chat.sendMessage(
      'What should I bring on my trip? Save a packing checklist in a note.',
    );

    await _waitFor(
      container,
      (state) => state.agent.phase == AgentSessionPhase.awaitingUnderstanding,
    );

    expect(
      await container.read(notesServiceProvider).listActiveNotes(),
      isEmpty,
    );
    expect(
      await db.agentTaskDao.getByStatuses(AgentTaskStatus.all),
      isNotEmpty,
    );
    chat.approveUnderstanding();
    await send;
    expect(
      (await container.read(notesServiceProvider).listActiveNotes())
          .single
          .title,
      'Packing checklist',
    );
  });

  test('mixedRequestWithUnavailableCapabilityCannotRunPartialPlan', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'mixed',
        actions: const ['Research the event', 'Create a note'],
        capabilities: const ['web_search', 'read_file'],
      ),
      'I could not safely perform that mixed request.',
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);

    await chat.sendMessage('Research the event and save it to a note.');
    await _waitFor(container, (state) => !state.isGenerating);

    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
  });

  test('indirectReminderRequestAsksForMissingDetails', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'action',
        outcome: 'Create a reminder',
        actions: const ['Create a reminder'],
        capabilities: const ['create_reminder'],
        missing: const ['time'],
        clarificationNeeded: true,
      ),
      'What time should I remind you?',
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);

    await chat.sendMessage("Could you make sure I don't miss my flight?");
    await _waitFor(container, (state) => !state.isGenerating);

    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
    expect(container.read(chatControllerProvider).pendingIntent, isNotNull);
  });

  test('ambiguousRequestDoesNotCreateAgentTask', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'ambiguous',
        actions: const ['Create or update a reminder'],
        capabilities: const ['create_reminder'],
        missing: const ['which reminder'],
        clarificationNeeded: true,
      ),
      'Which reminder do you mean?',
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);

    await chat.sendMessage('Change the reminder.');
    await _waitFor(container, (state) => !state.isGenerating);

    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
  });

  test('rejectedOrCancelledPendingRequestDoesNotStartAgent', () async {
    final engine = _QueueEngine([
      _intentJson(
        category: 'ambiguous',
        actions: const ['Create a reminder'],
        capabilities: const ['create_reminder'],
        missing: const ['time'],
        clarificationNeeded: true,
      ),
      'What time?',
      _intentJson(
        category: 'conversation',
        actions: const [],
        capabilities: const [],
        executable: false,
        negativeOrRejected: true,
      ),
      'Okay, I have not made that reminder.',
    ]);
    final container = buildContainer(engine);
    final chat = container.read(chatControllerProvider.notifier);

    await chat.sendMessage('Remind me to call Alex.');
    await _waitFor(container, (state) => !state.isGenerating);
    await chat.sendMessage('Never mind, cancel that request.');
    await _waitFor(container, (state) => !state.isGenerating);

    expect(await db.agentTaskDao.getByStatuses(AgentTaskStatus.all), isEmpty);
    expect(container.read(chatControllerProvider).pendingIntent, isNull);
  });
}

String _intentJson({
  String category = 'action',
  String outcome = 'Complete the requested task',
  List<String> actions = const ['Complete task'],
  Map<String, Object?> parameters = const {},
  List<String> capabilities = const ['create_note'],
  List<String> missing = const [],
  bool clarificationNeeded = false,
  bool executable = true,
  bool negativeOrRejected = false,
  String? response,
}) {
  return jsonEncode({
    'category': category,
    'outcome': outcome,
    'actions': actions,
    'entities': <String, Object?>{},
    'parameters': parameters,
    'missing': missing,
    'confidence': 0.9,
    'references': <String>[],
    'capabilities': capabilities,
    'clarification_needed': clarificationNeeded,
    'execution_authorized': executable,
    'negative_or_rejected': negativeOrRejected,
    'response': response,
  });
}

List<List<dynamic>> _capabilitiesFromPrompt(String prompt) {
  const openTag = '<available_capabilities>\n';
  const closeTag = '\n</available_capabilities>';
  final start = prompt.indexOf(openTag);
  final end = prompt.indexOf(closeTag, start + openTag.length);
  if (start < 0 || end < 0) {
    throw StateError('Prompt does not contain a capability block');
  }
  return (jsonDecode(prompt.substring(start + openTag.length, end)) as List)
      .cast<List<dynamic>>();
}

class _PromptTool implements AgentTool {
  const _PromptTool({
    required this.name,
    required this.description,
    this.availability = const ToolAvailability(),
  });

  @override
  final String name;

  @override
  final String description;

  @override
  final ToolAvailability availability;

  @override
  String get risk => ToolRisk.safe;

  @override
  ToolReversibility get reversibility => ToolReversibility.noSideEffects;

  @override
  Map<String, Object?> get parameterSchema => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'required': <String>[],
  };

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async => const ToolResult({});
}
