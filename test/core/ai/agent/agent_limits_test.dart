import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_conversation.dart';
import 'package:latentspace/core/ai/agent/agent_limits.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_gateway.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/test_database.dart';

InferenceToolCall _call(
  String name, [
  Map<String, Object?> arguments = const {},
]) => InferenceToolCall(name: name, arguments: arguments);

InferenceToolCall _open(String domain, String action) =>
    _call(ActionDirectory.inspectDomain, {'domain': domain, 'action': action});

InferenceToolCall _createNote(int number) =>
    _call('create_note', {'title': 'Note $number', 'content': 'Text'});

/// Answers each turn from a script, and keeps what the model was sent.
class _Engine implements StructuredInferenceEngine {
  final _script = <Stream<InferenceTurnEvent> Function()>[];
  final requests = <InferenceTurnRequest>[];

  /// What the model does in its first turn. That turn is kept apart, so
  /// [requests] holds the turns after it.
  List<InferenceTurnEvent>? opening;
  late InferenceTurnRequest openingRequest;

  void calls(List<InferenceToolCall> calls) =>
      _script.add(() => Stream.value(InferenceToolCallsRequested(calls)));
  void says(String text) =>
      _script.add(() => Stream.value(InferenceTextDelta(text)));
  void then(Stream<InferenceTurnEvent> Function() turn) => _script.add(turn);

  int get left => _script.length;

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    if (opening case final events?) {
      opening = null;
      openingRequest = request;
      return Stream.fromIterable(events);
    }
    requests.add(request);
    return _script.removeAt(0)();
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
  late InferenceCoordinator inference;
  late AgentRunner runner;

  setUp(() async {
    db = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    engine = _Engine();
    inference = InferenceCoordinator(engine);
    await inference.loadModel('model');
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<AgentRunResult> run(
    List<InferenceToolCall> opening, {
    AgentLimits limits = const AgentLimits(),
    ToolPermissionGrant grant = ToolPermissionGrant.allowOnce,
  }) {
    runner = AgentRunner(
      inferenceCoordinator: inference,
      toolRegistry: container.read(toolRegistryProvider),
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      settingsRepository: SettingsRepository(db.settingsDao),
      limits: limits,
    );
    engine.opening = [InferenceToolCallsRequested(opening)];
    return runner.runTask(
      userRequest: 'request',
      conversation: AgentConversation(
        gateway: ActionGateway(
          ActionDirectory(container.read(toolRegistryProvider)),
        ),
        budget: inference.inputBudget,
        instruction: 'Chat',
        history: const [],
        request: const InferenceUserMessage('request'),
      ),
      onPermissionDecision: (_) async => grant,
    );
  }

  Future<List<Note>> notes() =>
      container.read(notesServiceProvider).listActiveNotes();
  Future<String> note(String title, String content) async =>
      (await container
              .read(notesServiceProvider)
              .createNote(title: title, content: content))
          .id;

  /// The calls that ran. A refused call is stored too, with its own outcome.
  Future<List<String>> ran(AgentRunResult result) async => [
    for (final call in await db.agentToolCallDao.getForTask(result.taskId))
      if (outcomeOf(call.resultJson)?.outcome
          case ExecutionOutcome.succeeded || ExecutionOutcome.executionFailed)
        call.toolName,
  ];
  List<Map<String, Object?>> answers(InferenceTurnRequest request) => [
    for (final result
        in (request.messages.last as InferenceToolResultsMessage).results)
      result.response,
  ];

  test('the values are the approved ones', () {
    const limits = AgentLimits();
    expect(limits.modelTurns, 24);
    expect(limits.actions, 20);
    expect(limits.turnsWithoutProgress, 6);
  });

  group('long requests finish', () {
    test('seven area and action pairs', () async {
      final planner = container.read(schedulingServiceProvider);
      await planner.createTodo(title: 'Pay rent');
      await planner.createEvent(
        title: 'Dentist',
        startAt: DateTime(2030, 5, 7, 10),
        endAt: DateTime(2030, 5, 7, 11),
      );
      engine
        ..calls([
          _call('summarize_spending', {'month': '2030-05'}),
        ])
        ..calls([_open('notes', 'add')])
        ..calls([_createNote(1)])
        ..calls([_open('todos', 'add')])
        ..calls([
          _call('create_todo', {'title': 'Buy milk'}),
        ])
        ..calls([_open('todos', 'change')])
        ..calls([
          _call('complete_todo', {'item': 'Pay rent'}),
        ])
        ..calls([_open('calendar', 'add')])
        ..calls([
          _call('create_event', {
            'title': 'Review',
            'start_at': '2030-05-08T09:00',
            'end_at': '2030-05-08T10:00',
          }),
        ])
        ..calls([_open('calendar', 'change')])
        ..calls([
          _call('update_event', {'item': 'Dentist', 'start_at': '16:00'}),
        ])
        ..calls([_open('memory', 'add')])
        ..calls([
          _call('save_memory', {'kind': 'routine', 'value': 'Reviews weekly'}),
        ])
        ..says('Your week is ready.');
      final result = await run([_open('finances', 'read')]);

      expect(result.errorDetails, isNull);
      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
      expect(await ran(result), [
        'summarize_spending',
        'create_note',
        'create_todo',
        'complete_todo',
        'create_event',
        'update_event',
        'save_memory',
      ]);
      final calls = await db.agentToolCallDao.getForTask(result.taskId);
      expect(calls.map((call) => call.errorDetails), everyElement(isNull));
    });

    test('eight notes with eight events', () async {
      final ids = [
        for (var i = 1; i <= 8; i++)
          await note('Course $i', 'The exam is on 2030-05-0$i.'),
      ];
      for (final id in ids) {
        engine.calls([
          _call('read_note', {'id': id}),
        ]);
      }
      engine.calls([_open('calendar', 'add')]);
      for (var i = 1; i <= 8; i++) {
        engine.calls([
          _call('create_event', {
            'title': 'Exam $i',
            'start_at': '2030-05-0${i}T09:00',
            'end_at': '2030-05-0${i}T10:00',
          }),
        ]);
      }
      engine.says('All eight exams are in your calendar.');
      final result = await run([_open('notes', 'read')]);

      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
      expect(result.stepsUsed, 19);
      expect(await ran(result), hasLength(16));
      expect(await db.select(db.scheduleEvents).get(), hasLength(8));
    });
  });

  group('at a limit the assistant still answers', () {
    /// Four per turn, because the results of one turn have to fit together.
    void createNotes(int count) {
      for (var i = 1; i <= count; i += 4) {
        engine.calls([for (var j = i; j < i + 4; j++) _createNote(j)]);
      }
    }

    /// The last turn has no functions and comes after everything was answered.
    void expectLastTurn(InferenceTurnRequest request) {
      expect(request.tools, isEmpty);
      expect(request.systemInstruction, contains('reached its limit'));
      expect(request.messages.last, isA<InferenceToolResultsMessage>());
    }

    test('after twenty actions, the next one does not run', () async {
      createNotes(20);
      engine
        ..calls([_createNote(21), _createNote(22)])
        ..says('I saved 20 of the 22 notes.');
      final result = await run([_open('notes', 'add')]);

      expect(result.status, AgentTaskStatus.failed);
      expect(
        result.finalAnswer,
        'I saved 20 of the 22 notes.',
        reason: '${result.errorDetails}',
      );
      expect(result.errorDetails, AgentLimit.actions.reason);
      expect(await notes(), hasLength(20));
      expectLastTurn(engine.requests.last);
      expect(answers(engine.requests.last).map((answer) => answer['status']), [
        'not_executed',
        'not_executed',
      ]);

      final task = (await db.agentTaskDao.findById(result.taskId))!;
      expect(task.status, AgentTaskStatus.failed);
      expect(task.errorDetails, AgentLimit.actions.reason);
      expect(task.resultPayload, result.finalAnswer);
      final events = await db.agentEventDao.getForTask(result.taskId);
      expect(events.last.eventType, AgentEventType.taskFailed);
    });

    test('exactly twenty actions are not a limit', () async {
      createNotes(20);
      engine.says('Saved all 20.');
      final result = await run([_open('notes', 'add')]);
      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
    });

    test('after the last turn, its calls still run', () async {
      engine
        ..calls([_createNote(1)])
        ..calls([_createNote(2)])
        ..says('Two are saved.');
      final result = await run([
        _open('notes', 'add'),
      ], limits: const AgentLimits(modelTurns: 3));
      expect(result.status, AgentTaskStatus.failed);
      expect(result.errorDetails, AgentLimit.modelTurns.reason);
      expect(result.finalAnswer, 'Two are saved.');
      expect(await notes(), hasLength(2));
      expectLastTurn(engine.requests.last);
    });

    test('an answer in the last allowed turn finishes the request', () async {
      engine
        ..calls([_createNote(1)])
        ..says('Saved.');
      final result = await run([
        _open('notes', 'add'),
      ], limits: const AgentLimits(modelTurns: 3));
      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
    });

    test('six turns in which nothing ran', () async {
      for (var i = 0; i < 5; i++) {
        engine.calls([_call('no_such_function')]);
      }
      engine.says('I could not do this.');
      final result = await run([_open('notes', 'add')]);

      expect(engine.left, 0, reason: 'the opening turn was the first of six');
      expect(result.status, AgentTaskStatus.failed);
      expect(result.finalAnswer, 'I could not do this.');
      expect(result.errorDetails, AgentLimit.turnsWithoutProgress.reason);
      expect(result.goalOutcome, GoalOutcome.noChange);
      expect(await ran(result), isEmpty);
    });

    test('an action starts the count of idle turns again', () async {
      final wrong = [_call('no_such_function')];
      for (var i = 0; i < 4; i++) {
        engine.calls(wrong);
      }
      engine.calls([_createNote(1)]);
      for (var i = 0; i < 5; i++) {
        engine.calls(wrong);
      }
      engine.says('Saved.');
      final result = await run([_open('notes', 'add')]);
      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
    });

    final failures = <String, Stream<InferenceTurnEvent> Function()>{
      'an error': () => Stream.error(
        const InferenceEngineException(code: 'GENERATE_FAILED', message: 'x'),
      ),
      'an unexpected error': () => Stream.error(StateError('internal detail')),
      'no words': () => const Stream.empty(),
      'another call': () => Stream.fromIterable([
        const InferenceTextDelta('I will save one more.'),
        InferenceToolCallsRequested([_createNote(9)]),
      ]),
      'a call written as text': () => Stream.value(
        const InferenceTextDelta(
          'inspectDomain: {"domain": "notes", "action": "add"}',
        ),
      ),
    };
    for (final MapEntry(key: name, value: turn) in failures.entries) {
      test('the plain reason is left when the last turn gives $name', () async {
        engine
          ..calls([_createNote(1)])
          ..then(turn);
        final result = await run([
          _open('notes', 'add'),
        ], limits: const AgentLimits(modelTurns: 2));
        expect(result.status, AgentTaskStatus.failed);
        expect(result.finalAnswer, isNull);
        expect(result.errorDetails, AgentLimit.modelTurns.reason);
        expect(await notes(), hasLength(1));
      });
    }

    test('Stop during the last turn cancels the request', () async {
      final silent = StreamController<InferenceTurnEvent>();
      final reached = Completer<void>();
      engine
        ..calls([_createNote(1)])
        ..then(() {
          reached.complete();
          return silent.stream;
        });
      final running = run([
        _open('notes', 'add'),
      ], limits: const AgentLimits(modelTurns: 2));
      await reached.future;
      await runner.cancelActiveTask();
      final result = await running;
      unawaited(silent.close());

      expect(result.status, AgentTaskStatus.cancelled);
      final task = await db.agentTaskDao.findById(result.taskId);
      expect(task!.status, AgentTaskStatus.cancelled);
    });
  });

  group('a lookup whose result was shortened', () {
    // One fits next to the functions and many repeats, two do not.
    final long = 'Bring the red folder. ' * 122;
    late String a;
    late String b;
    late InferenceToolCall readA;
    late InferenceToolCall readB;

    setUp(() async {
      a = await note('A', long);
      b = await note('B', long);
      readA = _call('read_note', {'id': a});
      readB = _call('read_note', {'id': b});
    });

    test('is given back in full from storage, without running again', () async {
      engine
        ..calls([readA])
        ..calls([readB])
        ..calls([readA])
        ..says('Both say to bring the red folder.');
      final result = await run([_open('notes', 'read')]);

      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
      final shortened = engine.requests[2].messages
          .whereType<InferenceToolResultsMessage>()
          .expand((message) => message.results)
          .where((answer) => answer.response.containsKey('shortened'));
      expect(shortened, isNotEmpty);
      final again = answers(engine.requests[3]).single;
      expect(again['status'], 'done');
      expect('$again', contains('red folder'));
      expect(await ran(result), ['read_note', 'read_note']);
    });

    test('is refused while it can still be read in full', () async {
      engine
        ..calls([readA])
        ..calls([readA, readA])
        ..says('Done.');
      final result = await run([_open('notes', 'read')]);
      for (final answer in answers(engine.requests[2])) {
        expect(answer['status'], 'already_done');
        expect(answer['error'], contains('above'));
      }
      expect(await ran(result), ['read_note']);
    });

    test('counts as progress only once, so going in circles ends', () async {
      engine
        ..calls([readA])
        ..calls([readB]);
      // Two times something is brought back, then six times nothing new.
      for (var i = 0; i < 4; i++) {
        engine
          ..calls([readA])
          ..calls([readB]);
      }
      engine.says('I keep reading the same two notes.');
      final result = await run([_open('notes', 'read')]);

      expect(engine.left, 0, reason: '${result.errorDetails}');
      expect(result.errorDetails, AgentLimit.turnsWithoutProgress.reason);
      expect(await ran(result), ['read_note', 'read_note']);
    });

    test('counts again after another action ran', () async {
      engine
        ..calls([readA])
        ..calls([readB])
        ..calls([readA])
        ..calls([readB])
        ..calls([_call('list_notes')])
        ..calls([readA])
        ..calls([readB])
        ..says('Done.');
      // Without a new start, the last two would be one idle turn too many.
      final result = await run([
        _open('notes', 'read'),
      ], limits: const AgentLimits(turnsWithoutProgress: 2));
      expect(result.errorDetails, isNull);
      expect(result.status, AgentTaskStatus.completed, reason: '${result.errorDetails}');
      expect(await ran(result), ['read_note', 'read_note', 'list_notes']);
    });
  });

  test('a lookup runs again after a change that reported an error', () async {
    // The row is stored, but reading it back fails.
    await db.customStatement(
      'CREATE TRIGGER unreadable AFTER INSERT ON todo_items '
      "BEGIN UPDATE todo_items SET created_at = 'broken' WHERE id = NEW.id; END",
    );
    engine
      ..calls([_open('todos', 'add')])
      ..calls([
        _call('create_todo', {'title': 'Milk'}),
      ])
      ..calls([_open('notes', 'read')])
      ..calls([_call('list_notes')])
      ..says('Something went wrong.');
    final result = await run([_call('list_notes')]);

    // The second list_notes ran, instead of being answered from before.
    expect(await ran(result), ['list_notes', 'create_todo', 'list_notes']);
  });

  test('after a refusal another area can be opened in the same turn', () async {
    await note('Groceries', 'milk');
    engine
      ..calls([
        _call('delete_note', {'item': 'Groceries'}),
        _open('todos', 'add'),
      ])
      ..says('I kept the note.');
    final result = await run([
      _open('notes', 'delete'),
    ], grant: ToolPermissionGrant.deny);

    expect(result.status, AgentTaskStatus.completed);
    expect(answers(engine.requests.last).map((answer) => answer['status']), [
      'denied',
      'opened',
    ]);
    expect(await notes(), hasLength(1));
  });
}
