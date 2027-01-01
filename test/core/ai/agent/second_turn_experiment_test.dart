import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_session.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_budget_policy.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_input_budget.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_turn_budget.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/test_database.dart';

List<InferenceTurnEvent> _say(String text) => [InferenceTextDelta(text)];

List<InferenceTurnEvent> _call(
  String name, [
  Map<String, Object?> arguments = const {},
]) => [
  InferenceToolCallsRequested([
    InferenceToolCall(name: name, arguments: arguments),
  ]),
];

List<InferenceTurnEvent> _open(String domain, String action) =>
    _call(ActionDirectory.inspectDomain, {'domain': domain, 'action': action});

List<List<int>> _orders(List<int> items) => items.isEmpty
    ? [[]]
    : [
        for (final item in items)
          for (final rest in _orders([...items]..remove(item))) [item, ...rest],
      ];

/// Replays one list of events per turn. Without a script it never answers.
class _Engine implements StructuredInferenceEngine {
  final script = <List<InferenceTurnEvent>>[];
  final requests = <InferenceTurnRequest>[];
  final waiting = StreamController<InferenceTurnEvent>();

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    requests.add(request);
    return script.isEmpty
        ? waiting.stream
        : Stream.fromIterable(script.removeAt(0));
  }

  /// The notes the model was given, each counted once.
  List<String> get notes => {
    for (final request in requests)
      for (final message in request.messages)
        if (message is InferenceUserMessage && message.isFromApp) message.text,
  }.toList();

  @override
  Future<void> cancel() async {
    if (!waiting.isClosed) unawaited(waiting.close());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late _Engine engine;
  late InferenceCoordinator inference;
  late AgentRunner runner;
  late List<ToolPermissionRequest> prompts;

  setUp(() async {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    engine = _Engine();
    inference = InferenceCoordinator(engine);
    await inference.loadModel('model');
    prompts = [];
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

  /// Opens [action] in [domain], then plays [turns].
  Future<AgentRunResult> run(
    String action,
    List<List<InferenceTurnEvent>> turns, {
    String domain = 'notes',
    bool? givesSecondTurn = true,
    bool actsFirst = false,
    ToolPermissionGrant grant = ToolPermissionGrant.allowOnce,
    InferenceInputBudget? budget,
  }) {
    engine.script.addAll(turns);
    final directory = ActionDirectory(
      container.read(toolRegistryProvider).availableIn(const ToolEnvironment()),
    );
    const request = InferenceUserMessage('request');
    final opening = InferenceModelMessage(
      toolCalls:
          (_open(domain, action).single as InferenceToolCallsRequested).calls,
    );
    final inputBudget = budget ?? inference.inputBudget;
    return runner.runTask(
      userRequest: 'request',
      actions: givesSecondTurn == null
          ? ActionSession(
              directory: directory,
              budget: inputBudget,
              instruction: 'Chat',
              history: const [],
              request: request,
              opening: opening,
            )
          : ActionSession(
              directory: directory,
              budget: inputBudget,
              instruction: 'Chat',
              history: const [],
              request: request,
              opening: opening,
              givesSecondTurn: givesSecondTurn,
              actsFirst: actsFirst,
            ),
      onPermissionDecision: (request) async {
        prompts.add(request);
        return grant;
      },
    );
  }

  Future<Note> note(String title) => container
      .read(notesServiceProvider)
      .createNote(title: title, content: 'Body');
  Future<List<String>> titles() async => [
    for (final note
        in await container.read(notesServiceProvider).listActiveNotes())
      note.title,
  ];
  Future<List<AgentTask>> tasks() =>
      db.agentTaskDao.getByStatuses(AgentTaskStatus.all);

  test('is off unless the build asks for it', () async {
    final result = await run('delete', [
      _say('I have deleted it.'),
    ], givesSecondTurn: null);
    expect(result.finalAnswer, 'I have deleted it.');
    expect(engine.requests, hasLength(1));
  });

  test('a change that was only announced is made after one note', () async {
    final result = await run('add', [
      _say('I will add it now.'),
      _call('create_note', {'title': 'Books', 'content': 'Dune'}),
      _say('I added the note.'),
    ]);
    expect(await titles(), ['Books']);
    expect(engine.notes.single, contains('opened notes to add something'));
    expect(result.status, AgentTaskStatus.completed);
    expect(result.finalAnswer, 'I will add it now.\n\nI added the note.');
  });

  for (final allowed in [true, false]) {
    test('deleting still asks first: allowed $allowed', () async {
      await note('Groceries');
      await run(
        'delete',
        [
          _say('I have deleted it.'),
          _call('delete_note', {'item': 'Groceries'}),
          _say('Finished.'),
        ],
        grant: allowed
            ? ToolPermissionGrant.allowOnce
            : ToolPermissionGrant.deny,
      );
      expect(prompts.single.toolName, 'delete_note');
      expect(await titles(), allowed ? isEmpty : ['Groceries']);
      expect(engine.requests, hasLength(3), reason: 'no second note');
    });
  }

  for (final question in [
    'What should it say?',
    'What should it say? For example, a list of books.',
    '内容は何ですか？',
  ]) {
    test('a question waits for the user: $question', () async {
      final result = await run('add', [_say(question)]);
      expect(result.finalAnswer, question);
      expect(engine.requests, hasLength(1));
      expect(await tasks(), isEmpty);
    });
  }

  test('the extra turn may end in a question, and forces nothing', () async {
    final result = await run('add', [
      _say('I will add it.'),
      _say('What should it say?'),
    ]);
    expect(result.finalAnswer, 'I will add it.\n\nWhat should it say?');
    expect(result.taskId, isEmpty);
    expect(await tasks(), isEmpty);
    expect(await titles(), isEmpty);
    expect(engine.notes.single, contains('ask the user'));
  });

  test('the same answer again is shown once', () async {
    final result = await run('add', [_say('I will.'), _say('I will.')]);
    expect(result.finalAnswer, 'I will.');
  });

  test('an empty second turn leaves the first answer', () async {
    final result = await run('add', [_say('I will.'), _say('')]);
    expect(result.status, AgentTaskStatus.completed);
    expect(result.finalAnswer, 'I will.');
  });

  test('there is only one more turn, also after opening again', () async {
    final result = await run('add', [
      _say('I will add it.'),
      _open('todos', 'add'),
      _say('I have added it.'),
    ]);
    expect(result.finalAnswer, 'I will add it.\n\nI have added it.');
    expect(engine.requests, hasLength(3));
    expect(engine.notes, hasLength(1));
  });

  test('acting first changes only the instruction of an open area', () async {
    for (final actsFirst in [false, true]) {
      await run(
        'add',
        [_say('What should it say?')],
        givesSecondTurn: false,
        actsFirst: actsFirst,
      );
    }
    final [today, direct] = engine.requests;
    expect(today.systemInstruction, contains('first write one short sentence'));
    expect(direct.systemInstruction, isNot(contains('first write')));
    expect(direct.systemInstruction, contains('right away'));
    expect(direct.systemInstruction, contains('ask the user instead'));
    expect(
      [for (final tool in direct.tools) tool.toJson()],
      [for (final tool in today.tools) tool.toJson()],
    );
  });

  test('opening an area to read gives no extra turn', () async {
    await run('read', [_say('I have deleted it.')]);
    expect(engine.requests, hasLength(1));
  });

  test('a lookup does not count as the change', () async {
    await note('Groceries');
    await run('delete', [
      _call('list_notes'),
      _say('I have deleted it.'),
      _call('delete_note', {'item': 'Groceries'}),
      _say('Deleted.'),
    ]);
    expect(engine.notes, hasLength(1));
    expect(await titles(), isEmpty);
  });

  group('no extra turn once a changing function was called', () {
    test('and succeeded, even if the area is opened again', () async {
      await run('add', [
        _call('create_note', {'title': 'Books', 'content': 'Dune'}),
        _open('notes', 'add'),
        _say('I added it.'),
      ]);
      expect(engine.notes, isEmpty);
      expect(await titles(), ['Books']);
    });

    test('and was denied, even if the area is opened again', () async {
      await note('Groceries');
      await run('delete', [
        _call('delete_note', {'item': 'Groceries'}),
        _open('notes', 'read'),
        _open('notes', 'delete'),
        _say('I kept it.'),
      ], grant: ToolPermissionGrant.deny);
      expect(engine.notes, isEmpty);
      expect(prompts, hasLength(1));
      expect(await titles(), ['Groceries']);
    });

    test('and was refused because the item is unclear', () async {
      await run('delete', [
        _call('delete_note', {'item': 'Gym'}),
        _say('Which note do you mean?'),
      ]);
      expect(engine.notes, isEmpty);
    });
  });

  test('catching up on one change never repeats another', () async {
    final result = await run('add', [
      _call('create_note', {'title': 'Party', 'content': 'cake'}),
      _open('todos', 'add'),
      _say('I added both.'),
      // Different words, so the check for identical calls would miss it.
      [
        ..._open('notes', 'add'),
        ..._call('create_note', {'title': 'Party!', 'content': 'cake'}),
      ],
      _open('todos', 'add'),
      _call('create_todo', {'title': 'Balloons'}),
      _say('Both are saved.'),
    ]);
    expect(engine.notes.single, contains('opened todos to add'));
    expect(await titles(), ['Party']);
    final todos = await db.select(db.todoItems).get();
    expect(todos.map((todo) => todo.title), ['Balloons']);
    expect(result.status, AgentTaskStatus.completed);
  });

  group('a change from before the note is never made again', () {
    final reopen = _open('notes', 'add');
    final again = _call('create_note', {'title': 'Party!', 'content': 'cake'});
    final missing = _call('create_todo', {'title': 'Balloons'});

    Future<List<String>> todos() async => [
      for (final todo in await db.select(db.todoItems).get()) todo.title,
    ];

    /// The note was saved and the to-do only announced. Then [turns] follow.
    Future<AgentRunResult> runAfterNote(List<List<InferenceTurnEvent>> turns) =>
        run('add', [
          _call('create_note', {'title': 'Party', 'content': 'cake'}),
          _open('todos', 'add'),
          _say('I added both.'),
          ...turns,
          for (var i = 0; i < 10; i++) _say('Both are saved.'),
        ]);

    test('in the same reply, after the missing change', () async {
      await runAfterNote([
        [...missing, ...reopen, ...again],
      ]);
      expect(engine.notes, hasLength(1));
      expect(await todos(), ['Balloons']);
      expect(await titles(), ['Party']);
    });

    test('in a later turn, after the missing change', () async {
      await runAfterNote([missing, reopen, again]);
      expect(await todos(), ['Balloons']);
      expect(await titles(), ['Party']);
      final results = engine.requests.last.messages
          .whereType<InferenceToolResultsMessage>()
          .expand((message) => message.results);
      final refused = results.last.response;
      expect(refused['status'], 'not_executed');
      expect(refused['error'], contains('already'));
    });

    test('after the missing change was refused', () async {
      await runAfterNote([
        [
          ..._call('create_todo', {'due_at': 'soon'}),
          ...reopen,
          ...again,
        ],
      ]);
      expect(await todos(), isEmpty);
      expect(await titles(), ['Party']);
    });

    test('in any order of calls, in one reply or one by one', () async {
      final calls = [missing, reopen, again, _open('todos', 'add'), again];
      final orders = _orders([0, 1, 2, 3, 4]);
      expect(orders, hasLength(120));
      for (final order in orders) {
        for (final inOneReply in [true, false]) {
          await db.delete(db.notes).go();
          engine.script.clear();
          final turns = [for (final i in order) calls[i]];
          await runAfterNote(
            inOneReply
                ? [
                    [for (final turn in turns) ...turn],
                  ]
                : turns,
          );
          expect(await titles(), ['Party'], reason: '$order $inOneReply');
        }
      }
    });

    test('a second item is not deleted instead', () async {
      await note('Groceries');
      await note('Trip');
      await run('delete', [
        _call('delete_note', {'item': 'Groceries'}),
        _open('todos', 'add'),
        _say('Done.'),
        [
          ...missing,
          ..._open('notes', 'delete'),
          ..._call('delete_note', {'item': 'Trip'}),
        ],
        _say('Done.'),
      ]);
      expect(prompts, hasLength(1));
      expect(await titles(), ['Trip']);
      expect(await todos(), ['Balloons']);
    });

    test('but the missing change may have several items', () async {
      await runAfterNote([
        [
          ...missing,
          ..._call('create_todo', {'title': 'Candles'}),
          // Identical calls are refused as always.
          ...missing,
        ],
      ]);
      expect(await todos(), unorderedEquals(['Balloons', 'Candles']));
    });
  });

  test('Stop during the extra turn ends the request', () async {
    final running = run('add', [_say('I will add it.')]);
    while (engine.requests.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await runner.cancelActiveTask();
    final result = await running;
    expect(result.status, AgentTaskStatus.cancelled);
    expect(await titles(), isEmpty);
    expect(runner.isRunning, isFalse);
  });

  test('without room for the note, the first answer stands', () async {
    await run('add', [_say('I will add it.'), _say('x')]);
    final first = inference.inputBudget.estimateTurn(engine.requests.first);
    engine.requests.clear();
    final result = await run(
      'add',
      [_say('I will add it.')],
      budget: InferenceInputBudget(
        policy: InferenceBudgetPolicy(
          inputLimitTokens: first + 20,
          safetyMarginTokens: 0,
        ),
      ),
    );
    expect(result.status, AgentTaskStatus.completed);
    expect(result.finalAnswer, 'I will add it.');
    expect(engine.requests, hasLength(1));
  });

  test('trimming never drops the request that the note is about', () {
    final request = InferenceTurnRequest(
      systemInstruction: 'Chat',
      messages: [
        InferenceUserMessage('old ${'word ' * 200}'),
        const InferenceModelMessage(text: 'old answer'),
        const InferenceUserMessage('Add a note'),
        const InferenceModelMessage(text: 'I will add it.'),
        const InferenceUserMessage('note', isFromApp: true),
      ],
    );
    final fitted = InferenceInputBudget(
      policy: InferenceBudgetPolicy(
        inputLimitTokens: 100,
        safetyMarginTokens: 0,
      ),
    ).fitTurn(request)!;
    expect(
      [
        for (final message in fitted.messages.whereType<InferenceUserMessage>())
          message.text,
      ],
      ['Add a note', 'note'],
    );
  });
}
