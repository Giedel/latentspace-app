import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_gateway.dart';
import 'package:latentspace/core/ai/agent/agent_conversation.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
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

  /// What the model does in its first turn. That turn is kept apart, so
  /// [requests] holds the turns after it.
  List<InferenceTurnEvent>? opening;
  late InferenceTurnRequest openingRequest;
  final _open = <StreamController<InferenceTurnEvent>>[];

  @override
  Stream<InferenceTurnEvent> generateTurn(InferenceTurnRequest request) {
    if (opening case final events?) {
      opening = null;
      openingRequest = request;
      return Stream.fromIterable(events);
    }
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

  late AgentConversation session;
  Future<AgentRunResult> run(
    String action, {
    String? answer,
    InferenceToolCall? opening,
    List<InferenceToolCall> others = const [],
    ToolPermissionGrant grant = ToolPermissionGrant.allowOnce,
    String request = 'request',
    List<InferenceMessage> history = const [
      InferenceUserMessage('Earlier'),
      InferenceModelMessage(text: 'Yes'),
    ],
  }) {
    engine.opening = [
      InferenceTextDelta(answer ?? 'Let me look.'),
      if (answer == null)
        InferenceToolCallsRequested([
          opening ??
              InferenceToolCall(
                name: ActionDirectory.inspectDomain,
                arguments: {'domain': 'notes', 'action': action},
              ),
          ...others,
        ]),
    ];
    return runner.runTask(
      userRequest: 'request',
      conversation: session = AgentConversation(
        gateway: ActionGateway(
          ActionDirectory(container.read(toolRegistryProvider)),
        ),
        budget: inference.inputBudget,
        instruction: 'Chat',
        history: history,
        request: InferenceUserMessage(request),
      )..onText = texts.add,
      onPermissionDecision: (request) async {
        prompts.add(request);
        return grant;
      },
    );
  }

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
    expect(texts, containsAllInOrder(['You have one', 'You have one note.']));
    final call = (await db.agentToolCallDao.getForTask(result.taskId)).single;
    expect(call.toolName, 'list_notes');
    expect(call.approvalState, ApprovalState.notRequired);
    final events = await db.agentEventDao.getForTask(result.taskId);
    expect(events.first.metadataJson, contains('Let me look.'));

    // Nothing the model already read has changed, so nothing is read again.
    final request = engine.requests.single;
    expect(request.systemInstruction, 'Chat');
    expect(engine.openingRequest.systemInstruction, 'Chat');
    expect(engine.openingRequest.tools, hasLength(request.tools.length));
    expect((request.messages.first as InferenceUserMessage).text, 'Earlier');
    expect(lastResult()['status'], 'done');
    expect(session.continuation, hasLength(6));
  });

  test('an answer in the first turn leaves no record', () async {
    // A plain answer needs no task, so a stored one is not in its way.
    final other = await AgentTaskRepository(db.agentTaskDao)
        .create(userRequest: 'Another one');
    final result = await run('', answer: 'The sky scatters blue light.');

    expect(result.status, AgentTaskStatus.completed);
    expect(result.taskId, isEmpty);
    expect(result.finalAnswer, 'The sky scatters blue light.');
    expect(session.introduction, isEmpty);
    expect(session.turns, 1);
    expect(session.continuation, hasLength(4));
    expect((await tasks()).map((task) => task.id), [other.id]);
  });

  test(
    'a call the model writes as text is a call in the first turn too',
    () async {
      engine.script.add(const [InferenceTextDelta('What should it say?')]);
      final result = await run(
        '',
        answer: 'inspectDomain: {"domain": "notes", "action": "add"}',
      );
      expect(result.finalAnswer, 'What should it say?');
      expect(
        engine.requests.single.tools.map((tool) => tool.name),
        contains('create_note'),
      );
    },
  );

  test('opening an action declares only its tools', () async {
    engine.script.addAll([
      [_call('list_notes')],
      const [InferenceTextDelta('Done looking.')],
      const [InferenceTextDelta('Done looking.')],
    ]);
    await run('delete');
    final declared = engine.requests.first.tools.map((tool) => tool.name);
    expect(declared, containsAll(['inspectDomain', 'delete_note']));
    expect(declared, isNot(contains('create_note')));
    expect(engine.requests.last.tools, hasLength(declared.length));
    expect(session.continuation, isNull);
  });

  test('a question back after opening an area changed nothing', () async {
    engine.script.add(const [InferenceTextDelta('What time?')]);
    final result = await run('add');
    expect(result.finalAnswer, 'What time?');
    expect(result.goalOutcome, GoalOutcome.noChange);
    expect((await tasks()).single.status, AgentTaskStatus.completed);
    expect(runner.isRunning, isFalse);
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

    test('the one that fits is found by its name', () async {
      await expense(300, 'zebra snack');
      await expense(5000, 'lunch');
      final result = await delete('zebra snack');
      expect(result.status, AgentTaskStatus.completed);
      expect(prompts, hasLength(1));
      expect(await left(), ['lunch']);
      expect(lastResult(), isNot(contains('id')));
    });

    test(
      'several that fit are shown to the model, and none is deleted',
      () async {
        await expense(300, 'zebra snack');
        await expense(700, 'monkey snack');
        final result = await delete('snack');
        expect(lastResult()['status'], 'not_executed');
        expect('${lastResult()['items']}', contains('zebra snack, 2026-12-27'));
        expect(
          '${lastResult()['items']}',
          contains('monkey snack, 2026-12-27'),
        );
        expect(prompts, isEmpty);
        expect(await left(), hasLength(2));
        // Its words are shown as they are, next to what really happened.
        expect(result.finalAnswer, 'Deleted it.');
        expect(result.goalOutcome, GoalOutcome.notAchieved);
      },
    );

    test('the model can pick one of those by its id', () async {
      await expense(300, 'zebra snack');
      await expense(700, 'monkey snack');
      final all = await container
          .read(financeServiceProvider)
          .listTransactions();
      final id = all.firstWhere((item) => item.note == 'zebra snack').id;
      engine.script.add([
        _call('delete_transaction', {'item': 'snack'}),
      ]);
      await delete(id);
      expect(await left(), ['monkey snack']);
    });

    test('a partly fitting expense is never deleted', () async {
      await expense(300, 'zebra snack');
      await delete('lion snack');
      expect(lastResult()['error'], contains('similar'));
      expect(await left(), hasLength(1));
    });

    test('the model is told when nothing fits', () async {
      await expense(300, 'zebra snack');
      await delete('rent');
      expect(lastResult()['error'], 'No item is called "rent".');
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

  test('deleting names the item, and "no" is told to the model', () async {
    final kept = await note('Groceries');
    final delete = _call('delete_note', {'item': kept.id});
    engine.script.addAll([
      [delete],
      [delete],
      const [InferenceTextDelta('Okay, I kept it.')],
    ]);
    final result = await run('delete', grant: ToolPermissionGrant.deny);
    expect(prompts.single.target, 'Groceries', reason: 'asked only once');
    expect(lastResult()['status'], 'denied');
    expect(await notes(), hasLength(1));
    expect(result.status, AgentTaskStatus.completed);
    expect(result.finalAnswer, 'Okay, I kept it.');
    expect(session.continuation, isNull);
  });

  test('the words of the model are shown as they are', () async {
    await note('Groceries');
    for (final words in [
      'What is the note called?',
      'I have deleted the note.',
      'Sure, I will list your notes.',
    ]) {
      engine.requests.clear();
      engine.script.add([InferenceTextDelta(words)]);
      final result = await run('delete', request: 'Delete my groceries note');
      expect(result.finalAnswer, words);
      expect(result.goalOutcome, GoalOutcome.noChange);
      expect(engine.requests, hasLength(1), reason: 'nothing pushed it on');
    }
    expect(await notes(), hasLength(1));
  });

  test('the domain the model opens is not exchanged for another', () async {
    engine.script.add(const [InferenceTextDelta('What should it say?')]);
    await run('add', request: 'Rename my Trip note to Travel');
    final declared = engine.requests.single.tools.map((tool) => tool.name);
    expect(declared, contains('create_note'));
    expect(declared, isNot(contains('update_note')));
  });

  test('what it says between steps stays, and each step has a name', () async {
    final activities = <String>[];
    await note('Groceries');
    engine.script.addAll([
      [
        const InferenceTextDelta('You have a note already.'),
        _call('inspectDomain', {
          'step': 'Getting ready to write',
          'domain': 'notes',
          'action': 'add',
        }),
        const InferenceTextDelta('ignored'),
      ],
      [
        _call('create_note', {
          'step': '  Saving\nyour note ',
          'title': 'Trip',
          'content': 'Pack',
        }),
      ],
      const [InferenceTextDelta('Saved it.')],
    ]);
    final running = run(
      '',
      opening: const InferenceToolCall(
        name: 'list_notes',
        arguments: {'step': 'Looking through your notes'},
      ),
    );
    session.onActivity = (function, activity) => activities.add('$activity');
    final result = await running;

    expect(result.finalAnswer, 'You have a note already.\n\nSaved it.');
    expect(texts.last, result.finalAnswer);
    expect(activities.skip(activities.length - 2), [
      'Getting ready to write',
      'Saving your note',
    ]);
    final events = await db.agentEventDao.getForTask(result.taskId);
    expect(
      [
        for (final event in events)
          if (event.eventType == AgentEventType.toolStarted) event.metadataJson,
      ],
      [
        '{"activity":"Looking through your notes"}',
        '{"activity":"Saving your note"}',
      ],
    );
    final calls = await db.agentToolCallDao.getForTask(result.taskId);
    expect(
      calls.map((call) => call.argumentsJson).join(),
      isNot(contains('"step"')),
    );
  });

  group('changing an event the way the model writes it', () {
    final day = DateTime(2030, 5, 7, 10);
    Future<ScheduleEvent> change(
      String request,
      Map<String, Object?> arguments,
    ) async {
      final planner = container.read(schedulingServiceProvider);
      final event = await planner.createEvent(
        title: 'Dentist',
        startAt: day,
        endAt: day.add(const Duration(hours: 1)),
      );
      engine.script.addAll([
        [_call('update_event', arguments)],
        for (var i = 0; i < 3; i++) const [InferenceTextDelta('On which day?')],
      ]);
      await run(
        '',
        request: request,
        opening: const InferenceToolCall(
          name: ActionDirectory.inspectDomain,
          arguments: {'domain': 'calendar', 'action': 'change'},
        ),
      );
      return (await planner.getEvent(event.id))!;
    }

    test('a time alone keeps the day and the length', () async {
      final moved = await change('Move my dentist appointment to 4 pm', {
        'item': 'dentist appointment',
        'start_at': '16:00',
        'end_at': '',
      });
      expect(moved.startAt.toLocal(), DateTime(2030, 5, 7, 16));
      expect(moved.endAt.difference(moved.startAt).inMinutes, 60);
      expect(moved.title, 'Dentist');
    });

    test('the time the model sends is used, and told back to it', () async {
      final moved = await change('Move my dentist appointment to 4 pm', {
        'item': 'Dentist',
        'start_at': '2030-05-08T10:10',
        'end_at': '2030-05-08T11:10',
      });
      expect(moved.startAt.toLocal(), DateTime(2030, 5, 8, 10, 10));
      expect(lastResult()['start_at'], '2030-05-08T10:10');
      expect(lastResult()['day'], 'Wednesday');
    });

    test('a time in another time zone is refused, not moved', () async {
      final kept = await change('Move my dentist to 4 pm', {
        'item': 'Dentist',
        'start_at': '2030-05-07T16:00:00Z',
      });
      expect(kept.startAt.toLocal(), day);
      expect(lastResult()['error'], contains('local time'));
    });

    test('a new end is not mistaken for a new start', () async {
      final moved = await change('Extend my dentist appointment until 1 pm', {
        'item': 'Dentist',
        'end_at': '2030-05-07T13:00',
      });
      expect(moved.startAt.toLocal(), day);
      expect(moved.endAt.toLocal(), DateTime(2030, 5, 7, 13));
    });
  });

  test('"Mark pay rent" finishes the to-do "Pay rent"', () async {
    final planner = container.read(schedulingServiceProvider);
    final todo = await planner.createTodo(title: 'Pay rent');
    engine.script.addAll([
      [
        _call('complete_todo', {'item': 'Mark pay rent'}),
      ],
      const [InferenceTextDelta('Done.')],
    ]);
    await run(
      '',
      request: 'Mark pay rent as done',
      opening: const InferenceToolCall(
        name: ActionDirectory.inspectDomain,
        arguments: {'domain': 'todos', 'action': 'change'},
      ),
    );
    expect(await planner.listOpenTodos(), isEmpty);
    expect(await planner.getTodo(todo.id), isNotNull);
  });

  group('two requests in one message', () {
    const planner = InferenceToolCall(
      name: ActionDirectory.inspectDomain,
      arguments: {'domain': 'todos', 'action': 'add'},
    );
    const library = InferenceToolCall(
      name: ActionDirectory.inspectDomain,
      arguments: {'domain': 'notes', 'action': 'add'},
    );
    final todo = _call('create_todo', {'title': 'Buy balloons'});
    final saved = _call('create_note', {'title': 'Party', 'content': 'cake'});
    Future<void> expectBoth() async {
      final todos = await container
          .read(schedulingServiceProvider)
          .listOpenTodos();
      expect(todos.single.title, 'Buy balloons');
      expect((await notes()).single.title, 'Party');
    }

    test('opening both areas at once does them one after the other', () async {
      engine.script.addAll([
        [todo],
        const [
          InferenceTextDelta('The to-do is there. Now the note.'),
          InferenceToolCallsRequested([library]),
        ],
        [saved],
        const [InferenceTextDelta('Added both.')],
      ]);
      final result = await run('', opening: planner, others: const [library]);
      expect(
        engine.requests.first.tools.map((tool) => tool.name),
        contains('create_todo'),
      );
      await expectBoth();
      expect(
        result.finalAnswer,
        'The to-do is there. Now the note.\n\nAdded both.',
      );
    });
  });

  for (final (name, saved) in [
    ('transport', 'Transport'),
    ('Gas', null),
    ('Salary', null), // An income category does not fit an expense.
  ]) {
    test('category "$name" is saved as $saved', () async {
      engine.script.addAll([
        [
          _call('create_transaction', {
            'kind': 'expense',
            'amount': 80,
            'currency': 'PHP',
            'category': name,
          }),
        ],
        const [InferenceTextDelta('Recorded.')],
      ]);
      await run(
        '',
        opening: const InferenceToolCall(
          name: ActionDirectory.inspectDomain,
          arguments: {'domain': 'finances', 'action': 'add'},
        ),
      );
      final finance = container.read(financeServiceProvider);
      final id = (await finance.listTransactions()).single.categoryId;
      final categories = await finance.listActiveCategories();
      expect(
        categories.where((item) => item.id == id).firstOrNull?.name,
        saved,
      );
      expect(
        lastResult()['remark'],
        saved == null ? contains('no category "$name"') : isNull,
      );
    });
  }

  test('a new event needs a full date, and an impossible one fails', () async {
    engine.script.addAll([
      [
        _call('create_event', {
          'title': 'Yoga',
          'start_at': '7:00',
          'end_at': '8:00',
        }),
      ],
      [
        _call('create_event', {
          'title': 'Yoga',
          'start_at': '2030-02-30T07:00',
          'end_at': '2030-02-30T08:00',
        }),
      ],
      const [InferenceTextDelta('That date does not exist.')],
    ]);
    final result = await run(
      '',
      opening: const InferenceToolCall(
        name: ActionDirectory.inspectDomain,
        arguments: {'domain': 'calendar', 'action': 'add'},
      ),
    );
    final refused =
        engine.requests[1].messages.last as InferenceToolResultsMessage;
    expect(
      refused.results.single.response['error'],
      contains('needs the date'),
    );
    expect(lastResult()['status'], 'failed');
    expect('${lastResult()}', contains('valid calendar date'));
    expect(result.finalAnswer, 'That date does not exist.');
    final found = await container
        .read(schedulingServiceProvider)
        .findEvents('Yoga');
    expect(found.items, isEmpty);
  });

  test(
    'a call to open a domain that is written as text still counts',
    () async {
      engine.script.addAll([
        const [
          InferenceTextDelta('inspectDomain: {\n "action": "add", '),
          InferenceTextDelta('"domain": "library"\n}'),
        ],
        [
          _call('create_note', {'title': 'Trip', 'content': 'Pack'}),
        ],
        const [InferenceTextDelta('Saved.')],
      ]);
      final result = await run(
        '',
        opening: const InferenceToolCall(name: 'list_notes', arguments: {}),
      );
      expect(result.finalAnswer, 'Saved.');
      expect(await notes(), hasLength(1));
    },
  );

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
        _call('inspectDomain', {'domain': 'notes', 'action': 'add'}),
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
    expect(result.status, AgentTaskStatus.completed);
    final calls = await db.agentToolCallDao.getForTask(result.taskId);
    expect(
      calls.map((call) => (call.toolName, outcomeOf(call.resultJson)?.outcome)),
      [
        ('list_notes', ExecutionOutcome.succeeded),
        ('list_notes', ExecutionOutcome.alreadyDone),
        ('create_note', ExecutionOutcome.succeeded),
        ('list_notes', ExecutionOutcome.succeeded),
      ],
    );
  });

  test(
    'a failed step is told to the model and stays marked as failed',
    () async {
      await note('Groceries');
      engine.script.addAll([
        [
          // Names no field to change, which only the tool itself rejects.
          _call('update_note', {'item': 'Groceries'}),
        ],
        const [InferenceTextDelta('I renamed it!')],
      ]);
      final result = await run('change');
      expect(lastResult()['status'], 'failed');
      expect(result.finalAnswer, 'I renamed it!');
      final events = await db.agentEventDao.getForTask(result.taskId);
      final step = events.lastWhere(
        (event) => event.eventType == AgentEventType.toolFinished,
      );
      expect(step.status, AgentEventStatus.failed);
    },
  );

  test('a wrong call that is never corrected is stored', () async {
    engine.script.addAll([
      [_call('create_note')],
      const [InferenceTextDelta('What should the note say?')],
    ]);
    final result = await run('add');
    expect(result.status, AgentTaskStatus.completed);
    expect(lastResult()['status'], 'not_executed');
    expect((await tasks()).single.goalOutcome, GoalOutcome.notAchieved.wire);
  });

  test('endless wrong calls stop with a failure', () async {
    engine.script.addAll([
      for (var i = 0; i < 20; i++) [_call('no_such_function')],
    ]);
    final result = await run('add');
    expect(result.status, AgentTaskStatus.failed);
    expect(engine.requests.length, lessThan(10));
    expect((await tasks()).single.status, AgentTaskStatus.failed);
  });

  test('cancelling works before and after the first action', () async {
    var running = run('delete');
    await pumpEventQueue();
    await runner.cancelActiveTask();
    expect((await running).status, AgentTaskStatus.cancelled);
    final stopped = (await tasks()).single;
    expect(stopped.status, AgentTaskStatus.cancelled);
    expect(stopped.goalOutcome, isNull);
    await db.agentTaskDao.deleteTask(stopped.id);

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
