import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_session.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/runtime/engines/litert/litert_turn_codec.dart';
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
    List<InferenceToolCall> others = const [],
    ToolPermissionGrant grant = ToolPermissionGrant.allowOnce,
    String request = 'request',
    List<InferenceMessage> history = const [
      InferenceUserMessage('Earlier'),
      InferenceModelMessage(text: 'Yes'),
    ],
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
      history: history,
      request: InferenceUserMessage(request),
      opening: InferenceModelMessage(
        toolCalls: [
          opening ??
              InferenceToolCall(
                name: ActionDirectory.inspectDomain,
                arguments: {'domain': 'library', 'action': action},
              ),
          ...others,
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

  test(
    'asking for the exact name makes the model try the words first',
    () async {
      await note('Groceries');
      engine.script.addAll([
        const [InferenceTextDelta('What is the note called?')],
        [
          _call('delete_note', {'item': 'groceries'}),
        ],
        const [InferenceTextDelta('Deleted "Groceries".')],
      ]);
      expect((await run('delete')).finalAnswer, 'Deleted "Groceries".');
      expect(
        (engine.requests[1].messages.last as InferenceUserMessage).text,
        contains('call delete_note now'),
      );
      expect(await notes(), isEmpty);
    },
  );

  test('the reminder names the item when the request contains it', () async {
    await note('Groceries');
    await note('Trip ideas');
    engine.script.addAll([
      const [InferenceTextDelta('What is the note called?')],
      [
        _call('delete_note', {'item': 'Trip ideas'}),
      ],
      const [InferenceTextDelta('Deleted it.')],
    ]);
    await run('delete', request: 'Please delete my trip ideas note');
    expect(
      (engine.requests[1].messages.last as InferenceUserMessage).text,
      contains('means "Trip ideas"'),
    );
    expect((await notes()).single.title, 'Groceries');
  });

  test('a note is not saved as a to-do when the planner is open', () async {
    engine.script.addAll([
      [
        _call('create_todo', {'title': 'Buy balloons'}),
      ],
      [
        _call('create_todo', {'title': 'Party'}),
      ],
      [
        _call('create_note', {'title': 'Party', 'content': 'cake'}),
      ],
      const [InferenceTextDelta('Added both.')],
    ]);
    await run(
      '',
      request:
          'Add buy balloons to my to-dos and a note titled Party with cake',
      opening: const InferenceToolCall(
        name: ActionDirectory.inspectDomain,
        arguments: {'domain': 'planner', 'action': 'add'},
      ),
    );
    final todos = await container
        .read(schedulingServiceProvider)
        .findTodos('Party');
    expect(todos.items, isEmpty);
    expect((await notes()).single.title, 'Party');
  });

  test('a note offered as a to-do with its text is saved as a note', () async {
    final asTodo = _call('create_todo', {
      'title': 'Party',
      'details': 'cake and music',
    });
    engine.script.addAll([
      [asTodo],
      [asTodo],
      const [InferenceTextDelta('Added it.')],
    ]);
    await run(
      '',
      request: 'Add a note titled Party with the text cake and music',
      opening: const InferenceToolCall(
        name: ActionDirectory.inspectDomain,
        arguments: {'domain': 'planner', 'action': 'add'},
      ),
    );
    final saved = (await notes()).single;
    expect((saved.title, saved.content), ('Party', 'cake and music'));
    expect(lastResult()['status'], 'already_done', reason: 'saved only once');
  });

  test('a note that was not saved is not reported as saved', () async {
    const claim = [InferenceTextDelta('I have added both.')];
    engine.script.addAll([
      [
        _call('create_todo', {'title': 'Buy balloons'}),
      ],
      [
        _call('create_todo', {'title': 'Party'}),
      ],
      claim,
      claim,
    ]);
    final result = await run(
      '',
      request: 'Add buy balloons to my to-dos and a note titled Party',
      opening: const InferenceToolCall(
        name: ActionDirectory.inspectDomain,
        arguments: {'domain': 'planner', 'action': 'add'},
      ),
    );
    expect(result.finalAnswer, contains('note was not saved'));
    expect(await notes(), isEmpty);
  });

  group('the user asked to change something', () {
    for (final (opening, request, tool) in [
      (
        const InferenceToolCall(
          name: ActionDirectory.inspectDomain,
          arguments: {'domain': 'library', 'action': 'add'},
        ),
        'Rename my Trip note to Travel',
        'update_note',
      ),
      (
        const InferenceToolCall(name: 'list_notes', arguments: {}),
        'Delete my Trip note',
        'delete_note',
      ),
    ]) {
      test('"$request" offers $tool at once', () async {
        engine.script.add(const [InferenceTextDelta('Which one?')]);
        engine.script.add(const [InferenceTextDelta('Which one?')]);
        engine.script.add(const [InferenceTextDelta('Which one?')]);
        await run('', request: request, opening: opening);
        final first = engine.requests.first;
        expect(first.tools.map((tool) => tool.name), contains(tool));
        expect(
          first.tools.map((tool) => tool.name),
          isNot(contains('create_note')),
        );
        // The conversation must show the call that was really answered.
        final call = first.messages.whereType<InferenceModelMessage>().last;
        expect(call.toolCalls.single.name, ActionDirectory.inspectDomain);
      });
    }

    test('asking for a page offers opening it, and only that', () async {
      engine.script.add(const [InferenceTextDelta('I have opened it.')]);
      engine.script.add(const [InferenceTextDelta('I have opened it.')]);
      final result = await run(
        '',
        request: 'Open my finances page',
        opening: const InferenceToolCall(
          name: ActionDirectory.inspectDomain,
          arguments: {'domain': 'finances', 'action': 'add'},
        ),
      );
      expect(
        engine.requests.first.tools.map((tool) => tool.name),
        contains('open_app_destination'),
      );
      expect(result.finalAnswer, contains("couldn't do that"));
    });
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
          arguments: {'domain': 'planner', 'action': 'change'},
        ),
      );
      return (await planner.getEvent(event.id))!;
    }

    test('a time alone keeps the day, the title, and the length', () async {
      final moved = await change('Move my dentist appointment to 4 pm', {
        'item': 'dentist appointment',
        'title': 'dentist appointment',
        'start_at': '16:00',
        'end_at': '',
      });
      expect(moved.startAt.toLocal(), DateTime(2030, 5, 7, 16));
      expect(moved.endAt.difference(moved.startAt).inMinutes, 60);
      expect(moved.title, 'Dentist');
    });

    test('the time the user wrote wins over the one the model sent', () async {
      final moved = await change('Move my dentist appointment to 4 pm', {
        'item': 'Dentist',
        'start_at': '2026-12-29T10:10',
        'end_at': '2026-12-29T11:10',
      });
      expect(moved.startAt.toLocal(), DateTime(2030, 5, 7, 16));
      expect(moved.endAt.difference(moved.startAt).inMinutes, 60);
    });

    test('a new end is not mistaken for a new start', () async {
      final moved = await change('Extend my dentist appointment until 1 pm', {
        'item': 'Dentist',
        'end_at': '2030-05-07T13:00',
      });
      expect(moved.startAt.toLocal(), day);
      expect(moved.endAt.toLocal(), DateTime(2030, 5, 7, 13));
    });

    test('a time alone goes with the day the user named', () async {
      final now = DateTime.now();
      final moved = await change('Move my dentist to tomorrow at 7', {
        'item': 'dentist',
        'start_at': '7:00',
      });
      expect(
        moved.startAt.toLocal(),
        DateTime(now.year, now.month, now.day + 1, 7),
      );
    });

    test('a time alone is not enough when the day is unclear', () async {
      final moved = await change('Move my dentist from Monday to Friday at 4', {
        'item': 'dentist',
        'start_at': '16:00',
      });
      expect(moved.startAt.toLocal(), day);
      final reply =
          engine.requests[1].messages.last as InferenceToolResultsMessage;
      expect(reply.results.single.response['error'], contains('date'));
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
        arguments: {'domain': 'planner', 'action': 'change'},
      ),
    );
    expect(await planner.listOpenTodos(), isEmpty);
    expect(await planner.getTodo(todo.id), isNotNull);
  });

  group('two requests in one message', () {
    const planner = InferenceToolCall(
      name: ActionDirectory.inspectDomain,
      arguments: {'domain': 'planner', 'action': 'add'},
    );
    const library = InferenceToolCall(
      name: ActionDirectory.inspectDomain,
      arguments: {'domain': 'library', 'action': 'add'},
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
        const [InferenceTextDelta('Added "Buy balloons".')],
        const [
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
      expect(result.finalAnswer, 'Added both.');
    });

    test('an area that was opened but not used is asked about once', () async {
      engine.script.addAll([
        [
          InferenceToolCallsRequested([...saved.calls, planner]),
        ],
        const [InferenceTextDelta('I have created the note.')],
        [todo],
        const [InferenceTextDelta('Added both.')],
      ]);
      await run('add');
      await expectBoth();

      // The model may have opened it for nothing.
      engine.script.addAll([
        [
          InferenceToolCallsRequested([...saved.calls, planner]),
        ],
        const [InferenceTextDelta('I have created the note.')],
        const [InferenceTextDelta('The note is saved.')],
      ]);
      expect((await run('add')).finalAnswer, 'The note is saved.');
    });
  });

  group('"Delete it"', () {
    const context = '[Today is Tuesday, December 29, 2026, 8:10 AM.]';
    Future<AgentRunResult> deleteIt(String item, String earlier) {
      engine.script.addAll([
        [
          _call('delete_note', {'item': item}),
        ],
        const [InferenceTextDelta('Deleted it.')],
      ]);
      return run(
        'delete',
        request: '$context${ActionSession.userMarker}Delete it',
        history: [
          InferenceUserMessage(earlier),
          const InferenceModelMessage(text: 'Done.'),
        ],
      );
    }

    for (final item in ['it', 'Today is Tuesday, December 29, 2026']) {
      test('"$item" means the item just spoken of', () async {
        await note('Gifts');
        await note('Groceries');
        await deleteIt(item, 'Add a note titled Gifts');
        expect(prompts.single.target, 'Gifts');
        expect((await notes()).single.title, 'Groceries');
      });
    }

    test('asks when the last exchange named none or several', () async {
      await note('Gifts');
      await note('Groceries');
      for (final earlier in ['Hello', 'Compare Gifts and Groceries']) {
        final result = await deleteIt('it', earlier);
        expect(result.finalAnswer, contains('which one you mean'));
        engine.script.clear();
      }
      expect(await notes(), hasLength(2));
    });
  });

  test('after a false claim the open function is named', () async {
    engine.script.addAll([
      const [InferenceTextDelta('I have added the note.')],
      [
        _call('create_note', {'title': 'Gifts', 'content': 'scarf'}),
      ],
      const [InferenceTextDelta('Added "Gifts".')],
    ]);
    await run('add');
    expect(
      (engine.requests[1].messages.last as InferenceUserMessage).text,
      contains('Call create_note'),
    );
    expect(await notes(), hasLength(1));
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
    });
  }

  test('when it still asks, the app looks the items up', () async {
    await note('Groceries');
    engine.script.addAll(const [
      [InferenceTextDelta('What is the id of the note?')],
      [InferenceTextDelta('I need the id.')],
      [InferenceTextDelta('Which note?')],
    ]);
    expect((await run('delete')).finalAnswer, 'Which note?');
    // The model reads the list as the result of its own call.
    final messages = engine.requests.last.messages;
    final call = messages[messages.length - 2] as InferenceModelMessage;
    expect(call.toolCalls.single.name, 'list_notes');
    expect('${lastResult()}', contains('change or delete it now'));
    expect(await notes(), hasLength(1));
  });

  test('a text is saved as a note only when the user asked for it', () async {
    final create = _call('create_note', {'title': 'Poem', 'content': 'Roses'});
    Future<int> ask(String request) async {
      engine.script
        ..clear()
        ..addAll([
          [create],
          const [InferenceTextDelta('Roses are red.')],
        ]);
      await run('add', request: request);
      return (await notes()).length;
    }

    expect(await ask('Write a poem for my sister'), 0);
    expect(await ask('Can you draft a birthday greeting?'), 0);
    expect(lastResult()['error'], contains('did not ask to save'));
    expect(await ask('Write a note with a poem'), 1);
    expect(await ask('Write this down: roses'), 2);
    expect(await ask('New idea: roses'), 3);
  });

  group('an event without a time', () {
    const openPlanner = InferenceToolCall(
      name: ActionDirectory.inspectDomain,
      arguments: {'domain': 'planner', 'action': 'add'},
    );
    Future<AgentRunResult> add(
      String request, [
      List<InferenceMessage> history = const [],
    ]) {
      engine.script.addAll([
        [
          _call('create_event', {
            'title': 'Yoga',
            'start_at': '2026-12-30T08:00',
            'end_at': '2026-12-30T10:00',
          }),
        ],
        const [InferenceTextDelta('Added.')],
      ]);
      return run('', opening: openPlanner, request: request, history: history);
    }

    Future<int> events() async =>
        (await container.read(schedulingServiceProvider).findEvents('Yoga'))
            .items
            .length;

    test('is not created: the app asks for the time', () async {
      const request = '[Today is Tuesday, 1:45 AM.]\n\nUser: Add yoga tomorrow';
      final result = await add(request);
      expect(result.finalAnswer, 'What time should "Yoga" be?');
      expect(await events(), 0);

      // A time from an unrelated earlier request does not count.
      engine.script.clear();
      final again = await add(request, const [
        InferenceUserMessage('Add a haircut at 3 pm'),
        InferenceModelMessage(text: 'Added your haircut.'),
      ]);
      expect(again.finalAnswer, 'What time should "Yoga" be?');
    });

    test('is moved to the day the user named', () async {
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1, 7);
      engine.script.addAll([
        [
          _call('create_event', {
            'title': 'Yoga',
            'start_at': '2020-01-01T7:00',
            'end_at': '2020-01-01T8:30:00Z',
          }),
        ],
        const [InferenceTextDelta('Added.')],
      ]);
      await run('', opening: openPlanner, request: 'Yoga tomorrow at 7 am');
      final event =
          (await container.read(schedulingServiceProvider).findEvents('Yoga'))
              .items
              .single;
      expect(event.startAt.toLocal(), tomorrow);
      expect(event.endAt.difference(event.startAt).inMinutes, 90);
    });

    test('starts at the time the user wrote', () async {
      await add('Add yoga tomorrow at 6 pm');
      final event =
          (await container.read(schedulingServiceProvider).findEvents('Yoga'))
              .items
              .single;
      expect(event.startAt.toLocal().hour, 18);
      expect(event.endAt.difference(event.startAt).inHours, 2);
    });

    test('is created once the user said when', () async {
      await add('Add yoga tomorrow at 7');
      expect(await events(), 1);
    });

    test('is never asked about twice', () async {
      await add('early', const [
        InferenceUserMessage('Add yoga tomorrow'),
        InferenceModelMessage(text: 'What time should "Yoga" be?'),
      ]);
      expect(await events(), 1);
    });

    test('uses the time of the request this one completes', () async {
      await add('tomorrow', const [
        InferenceUserMessage('Add yoga at 7 am'),
        InferenceModelMessage(text: 'On which day?'),
      ]);
      expect(await events(), 1);
    });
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

  test('categories are offered only when the user speaks of them', () async {
    Future<List<String>> offered(String request) async {
      engine.script.add(const [InferenceTextDelta('How much?')]);
      await run(
        '',
        request: request,
        opening: const InferenceToolCall(
          name: ActionDirectory.inspectDomain,
          arguments: {'domain': 'finances', 'action': 'add'},
        ),
      );
      return [for (final tool in engine.requests.last.tools) tool.name];
    }

    expect(
      await offered('I spent 250 on gas'),
      isNot(contains('create_category')),
    );
    expect(await offered('Add a category Gas'), contains('create_category'));
  });

  test('a ready lookup is not repeated by opening its domain', () async {
    await note('Groceries');
    engine.script.addAll([
      [
        _call('inspectDomain', {'domain': 'library', 'action': 'read'}),
      ],
      const [InferenceTextDelta('You have Groceries.')],
    ]);
    final result = await run(
      '',
      opening: const InferenceToolCall(name: 'list_notes', arguments: {}),
    );
    expect(lastResult()['status'], 'already_looked_up');
    expect(result.finalAnswer, 'You have Groceries.');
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

  test('a correction continues the conversation the engine has open', () async {
    await note('Groceries');
    engine.script.addAll(const [
      [InferenceTextDelta('I have deleted the note. ')],
      [InferenceTextDelta('I could not do it.')],
      [InferenceTextDelta('Which note?')],
    ]);
    await run('delete');
    final [first, second, ...] = engine.requests;
    expect(
      LiteRtTurnCodec.prefaceKey(second.preface),
      LiteRtTurnCodec.prefaceKey(
        InferenceTurnPreface(
          systemInstruction: first.systemInstruction,
          history: [
            ...first.messages,
            const InferenceModelMessage(text: 'I have deleted the note. '),
          ],
          tools: first.tools,
        ),
      ),
    );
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
    await note('Groceries');
    engine.script.addAll([
      [
        // Names no field to change, which only the tool itself rejects.
        _call('update_note', {'item': 'Groceries'}),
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
