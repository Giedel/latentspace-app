import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_session.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/test_database.dart';

InferenceToolCallsRequested _call(
  String name, [
  Map<String, Object?> arguments = const {},
]) => InferenceToolCallsRequested([
  InferenceToolCall(name: name, arguments: arguments),
]);

/// Replays one list of events per turn. An empty script never answers.
class _Engine implements StructuredInferenceEngine {
  final script = <List<InferenceTurnEvent>>[];
  final requests = <InferenceTurnRequest>[];
  final _open = <StreamController<InferenceTurnEvent>>[];

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    requests.add(request);
    if (script.isNotEmpty) return Stream.fromIterable(script.removeAt(0));
    _open.add(StreamController());
    return _open.last.stream;
  }

  @override
  Future<void> cancel() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late _Engine engine;
  late AgentRunner runner;
  late InferenceCoordinator inference;
  late List<ToolPermissionRequest> prompts;
  late List<String> texts;

  setUp(() async {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    engine = _Engine();
    inference = InferenceCoordinator(engine);
    await inference.loadModel('model');
    prompts = [];
    texts = [];
    runner = AgentRunner(
      inferenceCoordinator: inference,
      toolRegistry: container.read(toolRegistryProvider),
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      settingsRepository: SettingsRepository(db.settingsDao),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  late ActionSession session;
  Future<AgentRunResult> run(
    String action, {
    InferenceToolCall? opening,
    ToolPermissionGrant grant = ToolPermissionGrant.allowOnce,
  }) => runner.runTask(
    userRequest: 'request',
    actions: session = ActionSession(
      directory: ActionDirectory(
        container
            .read(toolRegistryProvider)
            .availableIn(const ToolEnvironment()),
      ),
      budget: inference.inputBudget,
      instruction: 'Chat',
      history: const [
        InferenceUserMessage('Earlier'),
        InferenceModelMessage(text: 'Yes'),
      ],
      request: const InferenceUserMessage('request'),
      opening: InferenceModelMessage(
        toolCalls: [
          opening ??
              InferenceToolCall(
                name: ActionDirectory.inspectDomain,
                arguments: {'domain': 'library', 'action': action},
              ),
        ],
      ),
      onText: texts.add,
    )..introduction = 'Let me look.',
    onUnderstandingConfirmation: (_) => fail('No plan card is expected'),
    onPermissionDecision: (request) async {
      prompts.add(request);
      return grant;
    },
  );

  Future<List<AgentTask>> tasks() =>
      db.agentTaskDao.getByStatuses(AgentTaskStatus.all);
  Map<String, Object?> lastResult() =>
      (engine.requests.last.messages.last as InferenceToolResultsMessage)
          .results
          .last
          .response;
  Future<Note> note(String title) => container
      .read(notesServiceProvider)
      .createNote(title: title, content: 'Body');
  Future<List<Note>> notes() =>
      container.read(notesServiceProvider).listActiveNotes();

  test('a lookup runs at once and continues the same conversation', () async {
    await note('Groceries');
    engine.script.add(const [
      InferenceTextDelta('You have one '),
      InferenceTextDelta('note.'),
    ]);
    final result = await run(
      '',
      opening: const InferenceToolCall(name: 'list_notes', arguments: {}),
    );

    expect(result.status, AgentTaskStatus.completed);
    expect(result.finalAnswer, 'You have one note.');
    expect(prompts, isEmpty);
    expect(texts, containsAllInOrder(['You have one ', 'You have one note.']));
    final call = (await db.agentToolCallDao.getForTask(result.taskId)).single;
    expect(call.toolName, 'list_notes');
    expect(call.approvalState, ApprovalState.notRequired);
    final events = await db.agentEventDao.getForTask(result.taskId);
    expect(events.first.metadataJson, contains('Let me look.'));

    // Nothing the model already read has changed, so nothing is read again.
    final request = engine.requests.single;
    expect(request.systemInstruction, 'Chat');
    expect((request.messages.first as InferenceUserMessage).text, 'Earlier');
    expect(lastResult()['status'], 'done');
    expect(lastResult()['note'], contains('sees only your answer'));
    expect(session.continuation, hasLength(6));
  });

  test('opening an action declares only its tools', () async {
    engine.script.addAll([
      [_call('list_notes')],
      const [InferenceTextDelta('Done looking.')],
    ]);
    await run('delete');
    final declared = engine.requests.first.tools.map((tool) => tool.name);
    expect(declared, containsAll(['inspectDomain', 'delete_note']));
    expect(declared, isNot(contains('create_note')));
    expect(engine.requests.last.tools, hasLength(declared.length));
    expect(session.continuation, isNull);
  });

  test('a question back to the user creates no task', () async {
    engine.script.add(const [InferenceTextDelta('What time?')]);
    final result = await run('add');
    expect(result.finalAnswer, 'What time?');
    expect(result.taskId, isEmpty);
    expect(await tasks(), isEmpty);
    expect(runner.isRunning, isFalse);
    expect(session.firstDomain, 'library');
    expect(session.startsWithLookup, isFalse);
  });

  group('deleting an expense by name', () {
    Future<void> expense(int amount, String note) => container
        .read(financeServiceProvider)
        .createTransaction(
          kind: 'expense',
          amountMinor: amount,
          currency: 'PHP',
          note: note,
          occurredAt: DateTime(2026, 12, 27),
        );
    Future<List<String?>> left() async => [
      for (final item
          in await container.read(financeServiceProvider).listTransactions())
        item.note,
    ];
    Future<AgentRunResult> delete(String item) {
      engine.script.addAll([
        [
          _call('delete_transaction', {'item': item}),
        ],
        const [InferenceTextDelta('Deleted it.')],
      ]);
      return run(
        '',
        opening: const InferenceToolCall(
          name: ActionDirectory.inspectDomain,
          arguments: {'domain': 'finances', 'action': 'delete'},
        ),
      );
    }

    test('the app finds the one that fits and names it', () async {
      await expense(300, 'zebra snack');
      await expense(5000, 'lunch');
      final result = await delete('zebra snack');
      expect(result.status, AgentTaskStatus.completed);
      expect(prompts, hasLength(1));
      expect(await left(), ['lunch']);
      expect(lastResult(), isNot(contains('id')));
    });

    test('the app asks when several fit, and deletes nothing', () async {
      await expense(300, 'zebra snack');
      await expense(700, 'monkey snack');
      final result = await delete('snack');
      expect(result.finalAnswer, contains('Which one do you mean?'));
      expect(result.finalAnswer, contains('zebra snack, 2026-12-27'));
      expect(result.finalAnswer, contains('monkey snack, 2026-12-27'));
      expect(prompts, isEmpty);
      expect(await left(), hasLength(2));
      expect(engine.requests, hasLength(1));
    });

    test('a partly fitting expense is never deleted unasked', () async {
      await expense(300, 'zebra snack');
      final result = await delete('lion snack');
      expect(result.finalAnswer, contains('not sure'));
      expect(await left(), hasLength(1));
    });

    test('the app says so when nothing fits', () async {
      await expense(300, 'zebra snack');
      final result = await delete('rent');
      expect(result.finalAnswer, contains("couldn't find \"rent\""));
      expect(await left(), hasLength(1));
    });
  });

  test('a change runs without asking and is never made twice', () async {
    final create = _call('create_note', {'title': 'Trip', 'content': 'Pack'});
    engine.script.addAll([
      [create],
      [create],
      const [InferenceTextDelta('Saved the note "Trip".')],
    ]);
    final result = await run('add');
    expect(result.status, AgentTaskStatus.completed);
    expect(prompts, isEmpty);
    expect(await notes(), hasLength(1));
    expect(lastResult()['status'], 'already_done');
  });

  test('deleting names the item, and "no" ends it unchanged', () async {
    final kept = await note('Groceries');
    engine.script.add([
      _call('delete_note', {'id': kept.id}),
    ]);
    final result = await run('delete', grant: ToolPermissionGrant.deny);
    expect(prompts.single.target, 'Groceries');
    expect(await notes(), hasLength(1));
    expect(result.status, AgentTaskStatus.completed);
    expect(result.finalAnswer, "Okay, I won't do that.");
    expect(session.continuation, isNull);
    expect(engine.requests, hasLength(1), reason: 'no further model turn');
  });

  test('asking for an id makes the app look the item up', () async {
    final gone = await note('Groceries');
    engine.script.addAll([
      const [InferenceTextDelta('What is the id of the note?')],
      [
        _call('delete_note', {'id': gone.id}),
      ],
      const [InferenceTextDelta('Deleted "Groceries".')],
    ]);
    expect((await run('delete')).finalAnswer, 'Deleted "Groceries".');
    // The model reads the list as the result of its own call.
    final messages = engine.requests[1].messages;
    final call = messages[messages.length - 2] as InferenceModelMessage;
    expect(call.toolCalls.single.name, 'list_notes');
    expect(
      '${(messages.last as InferenceToolResultsMessage).results.single.response}',
      allOf(contains('Groceries'), contains('change or delete it now')),
    );

    // With the list in hand, its question reaches the user.
    await note('Books');
    engine.script.addAll(const [
      [InferenceTextDelta('Id?')],
      [InferenceTextDelta('Which note?')],
    ]);
    expect((await run('delete')).finalAnswer, 'Which note?');
  });

  test('a change that never ran is not reported as done', () async {
    final kept = await note('Groceries');
    const lookup = InferenceToolCall(name: 'list_notes', arguments: {});
    const claim = [InferenceTextDelta('I have deleted the note.')];

    // Told so once, the model does it after all.
    engine.script.addAll([
      claim,
      [
        _call('inspectDomain', {'domain': 'library', 'action': 'delete'}),
      ],
      [
        _call('delete_note', {'id': kept.id}),
      ],
      claim,
    ]);
    final done = await run('delete', opening: lookup);
    expect(done.finalAnswer, 'I have deleted the note.');
    expect(await notes(), isEmpty);
    expect(prompts, hasLength(1));

    // Or it insists, and the app says what is true.
    await note('Books');
    engine.script.addAll([claim, claim]);
    final insisted = await run('delete', opening: lookup);
    expect(insisted.finalAnswer, contains('Nothing was changed'));
    expect(await notes(), hasLength(1));
  });

  test('an allowed delete runs', () async {
    final gone = await note('Groceries');
    engine.script.addAll([
      [
        _call('delete_note', {'id': gone.id}),
      ],
      const [InferenceTextDelta('Deleted "Groceries".')],
    ]);
    expect((await run('delete')).status, AgentTaskStatus.completed);
    expect(await notes(), isEmpty);
  });

  test('a request that stopped halfway never becomes history', () async {
    final running = run(
      '',
      opening: const InferenceToolCall(name: 'list_notes', arguments: {}),
    );
    for (var i = 0; i < 100 && engine.requests.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await runner.cancelActiveTask();
    expect((await running).status, AgentTaskStatus.cancelled);
    expect(session.continuation, isNull);
  });

  test('the same lookup runs once, until a change makes it outdated', () async {
    final create = _call('create_note', {'title': 'Trip', 'content': 'Pack'});
    engine.script.addAll([
      [_call('list_notes')],
      [
        _call('inspectDomain', {'domain': 'library', 'action': 'add'}),
      ],
      [create],
      [_call('list_notes')],
      const [InferenceTextDelta('Saved.')],
    ]);
    final result = await run(
      '',
      opening: const InferenceToolCall(name: 'list_notes', arguments: {}),
    );
    final repeated =
        (engine.requests[1].messages.last as InferenceToolResultsMessage)
            .results
            .single
            .response;
    expect(repeated['status'], 'already_done');
    expect(repeated['next'], contains('inspectDomain'));
    expect(result.status, AgentTaskStatus.completed);
    final calls = await db.agentToolCallDao.getForTask(result.taskId);
    expect(calls.map((call) => call.toolName), [
      'list_notes',
      'create_note',
      'list_notes',
    ]);
  });

  test('success claimed after a failed step is not shown', () async {
    engine.script.addAll([
      [
        _call('update_note', {'id': 'missing', 'title': 'New'}),
      ],
      const [InferenceTextDelta('I renamed it!')],
    ]);
    final result = await run('change');
    expect(result.status, AgentTaskStatus.failed);
    expect(result.finalAnswer, isNull);
    expect(result.errorDetails, isNot(contains('renamed')));
  });

  test('a wrong call is corrected before any task exists', () async {
    engine.script.addAll([
      [_call('create_note')],
      const [InferenceTextDelta('What should the note say?')],
    ]);
    final result = await run('add');
    expect(result.status, AgentTaskStatus.completed);
    expect(lastResult()['status'], 'not_executed');
    expect(await tasks(), isEmpty);
  });

  test('endless wrong calls stop with a failure', () async {
    engine.script.addAll([
      for (var i = 0; i < 20; i++) [_call('no_such_function')],
    ]);
    final result = await run('add');
    expect(result.status, AgentTaskStatus.failed);
    expect(engine.requests.length, lessThan(10));
    expect(await tasks(), isEmpty);
  });

  test('cancelling works before and after the first action', () async {
    var running = run('delete');
    await pumpEventQueue();
    await runner.cancelActiveTask();
    expect((await running).status, AgentTaskStatus.cancelled);
    expect(await tasks(), isEmpty);

    await engine._open.last.close();
    engine.script.add([_call('list_notes')]);
    running = run('delete');
    for (var i = 0; i < 100 && engine.requests.length < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await runner.cancelActiveTask();
    final result = await running;
    expect(result.status, AgentTaskStatus.cancelled);
    expect((await tasks()).single.status, AgentTaskStatus.cancelled);
  });
}
