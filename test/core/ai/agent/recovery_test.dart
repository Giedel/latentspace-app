// The rules of "Retry safety", "Several steps" and "When a task record exists"
// in AGENT_ENGINE.md, through the real runner, gateway and tools.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/task_evidence.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/change_check.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/agent_loop.dart';

typedef _Args = Map<String, Object?>;

/// Runs [around] instead of the tool, and [check] instead of its check.
class _Tool implements AgentTool, ChecksChange {
  _Tool(this._tool, {this.around, this.check});

  final AgentTool _tool;
  final Future<ToolResult> Function(Future<ToolResult> Function() run)? around;
  final Future<Object?> Function(Future<Object?> Function() stored)? check;
  int runs = 0;

  @override
  String get name => _tool.name;
  @override
  String get description => _tool.description;
  @override
  String get risk => _tool.risk;
  @override
  ToolBehavior get behavior => _tool.behavior;
  @override
  ToolReversibility get reversibility => _tool.reversibility;
  @override
  _Args get parameterSchema => _tool.parameterSchema;
  @override
  ToolAvailability get availability => _tool.availability;

  @override
  Future<ToolResult> execute(ToolContext context, _Args arguments) {
    runs++;
    Future<ToolResult> run() => _tool.execute(context, arguments);
    return around?.call(run) ?? run();
  }

  @override
  Future<Object?> stored(ToolContext context, _Args arguments) {
    Future<Object?> stored() async => switch (_tool) {
      final ChecksChange tool => await tool.stored(context, arguments),
      _ => null,
    };
    return check?.call(stored) ?? stored();
  }

  @override
  ChangeState compare(
    _Args arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => (_tool as ChecksChange).compare(
    arguments,
    before: before,
    after: after,
    result: result,
  );
}

class _FindingTool extends _Tool implements FindsTarget {
  _FindingTool(super.tool, {super.around, super.check});

  @override
  Future<TargetMatches> findTargets(String words) =>
      (_tool as FindsTarget).findTargets(words);
}

void main() {
  late AgentLoop loop;

  setUp(() async {
    loop = await AgentLoop.create();
    await loop.container.read(reminderNotificationServiceProvider).initialize();
  });
  tearDown(() => loop.close());

  const succeeded = ExecutionOutcome.succeeded;
  const failed = ExecutionOutcome.executionFailed;
  const notRun = ExecutionOutcome.notRun;
  const unknown = ExecutionOutcome.outcomeUnknown;
  const temporary = ExecutionOutcome.temporaryFailure;

  _Tool replace(
    String name, {
    Future<ToolResult> Function(Future<ToolResult> Function() run)? around,
    Future<Object?> Function(Future<Object?> Function() stored)? check,
  }) {
    late _Tool replaced;
    final tools = ToolRegistry();
    for (final tool in loop.tools.inOrder) {
      tools.register(
        tool.name == name
            ? replaced = tool is FindsTarget
                  ? _FindingTool(tool, around: around, check: check)
                  : _Tool(tool, around: around, check: check)
            : tool,
      );
    }
    loop.tools = tools;
    return replaced;
  }

  Future<List<String>> titles() async => [
    for (final note
        in await loop.container.read(notesServiceProvider).listActiveNotes())
      note.title,
  ];
  Future<void> note(String title) => loop.container
      .read(notesServiceProvider)
      .createNote(title: title, content: 'Body');
  Future<List<AgentTask>> tasks() =>
      loop.db.agentTaskDao.getByStatuses(AgentTaskStatus.all);

  /// Opens [area] for [action], makes each group of calls in a turn of its own
  /// and answers.
  Future<AgentRunResult> request(
    String area,
    String action,
    List<List<dynamic>> turns, {
    String answer = 'Done.',
    ToolPermissionGrant grant = ToolPermissionGrant.allowOnce,
  }) {
    loop.model.calls([open(area, action)]);
    for (final calls in turns) {
      loop.model.calls(calls.cast());
    }
    loop.model.says(answer);
    return loop.run(onPermission: (_) async => grant);
  }

  final milk = call('create_todo', {'title': 'Milk'});

  group('records', () {
    test('a plain answer and looking at an area leave none', () async {
      loop.model.says('Hello!');
      expect((await loop.run()).taskId, isEmpty);
      await request('notes', 'read', [], answer: 'Which note?');
      await request('projects', 'add', [], answer: 'There are no projects.');
      expect(await tasks(), isEmpty);
    });

    test('opening an area to change something leaves one', () async {
      for (final action in ['add', 'change', 'delete']) {
        final result = await request('notes', action, [], answer: 'I did it!');
        expect(result.status, AgentTaskStatus.completed);
        expect(result.goalOutcome, GoalOutcome.noChange);
      }
      expect(
        (await tasks()).map((task) => task.goalOutcome),
        everyElement(GoalOutcome.noChange.wire),
      );
    });

    test('so does a call that was refused', () async {
      final result = await request('notes', 'add', [
        [call('create_note')],
      ], answer: 'I saved your note.');
      expect(result.goalOutcome, GoalOutcome.notAchieved);
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.invalidArguments,
      ]);
      expect(await titles(), isEmpty);
    });

    test('a claim after a failure is not called work', () async {
      await note('Groceries');
      final result = await request('notes', 'change', [
        [
          call('update_note', {'item': 'Groceries'}),
        ],
      ], answer: 'I renamed it!');
      expect(result.finalAnswer, 'I renamed it!');
      expect(result.goalOutcome, GoalOutcome.notAchieved);
    });

    test('the same records always give the same goal outcome', () async {
      await note('Trip');
      final result = await request('notes', 'add', [
        [call('create_note')],
        [
          call('create_note', {'content': 'Milk'}),
        ],
        [
          call('read_note', {'id': 'nothing'}),
        ],
      ]);
      final task = (await tasks()).single;
      expect(result.goalOutcome, GoalOutcome.partial);
      expect(task.goalOutcome, result.goalOutcome!.wire);
      final again = TaskEvidence.fromStored(
        events: await loop.db.agentEventDao.getForTask(task.id),
        calls: await loop.callsOf(result),
        behaviorOf: (name) => loop.tools.find(name)?.behavior,
      );
      expect(again.goalOutcome(isFinished: true), result.goalOutcome);
      expect(again.opened, {
        (area: 'notes', action: again.calls.first.intent!.action),
      });
      // The wrong call was corrected, the lookup was not.
      expect(again.unsettled.map((call) => call.tool), ['read_note']);
    });

    test('calls of the same second keep their order', () async {
      final result = await request('notes', 'add', [
        for (var i = 0; i < 8; i++)
          [
            call('create_note', {'content': 'Note $i'}),
          ],
      ]);
      expect(
        [
          for (final call in await loop.callsOf(result))
            (jsonDecode(call.argumentsJson) as Map)['content'],
        ],
        [for (var i = 0; i < 8; i++) 'Note $i'],
      );
    });
  });

  group('corrected calls', () {
    test('a corrected argument makes the request complete', () async {
      final result = await request('calendar', 'add', [
        [
          call('create_reminder', {'title': 'Call', 'trigger_at': '16:00'}),
        ],
        [
          call('create_reminder', {
            'title': 'Call',
            'trigger_at': '2031-05-07T16:00',
          }),
        ],
      ]);
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.invalidArguments,
        succeeded,
      ]);
      expect(result.goalOutcome, GoalOutcome.allConfirmed);
    });

    test('so does a time that a service refused', () async {
      final result = await request('calendar', 'add', [
        [
          call('create_reminder', {
            'title': 'Call',
            'trigger_at': '2020-05-07T16:00',
          }),
        ],
        [
          call('create_reminder', {
            'title': 'Call',
            'trigger_at': '2031-05-07T16:00',
          }),
        ],
      ]);
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.invalidArguments,
        succeeded,
      ]);
      expect(result.goalOutcome, GoalOutcome.allConfirmed);
    });

    test('so does choosing one of the offered items', () async {
      await note('Trip one');
      await note('Trip two');
      loop.model
        ..calls([open('notes', 'change')])
        ..calls([
          call('update_note', {'item': 'Trip', 'title': 'Travel'}),
        ]);
      final one =
          (await loop.container.read(notesServiceProvider).listActiveNotes())
              .first
              .id;
      loop.model
        ..calls([
          call('update_note', {'item': one, 'title': 'Travel'}),
        ])
        ..says('Renamed.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.unclearTarget,
        succeeded,
      ]);
      expect(result.goalOutcome, GoalOutcome.allConfirmed);
    });

    test('so does opening the area that was missing', () async {
      final create = call('create_note', {'content': 'Milk'});
      loop.model
        ..calls([create])
        ..calls([open('notes', 'add')])
        ..calls([create])
        ..says('Saved.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.unavailable,
        succeeded,
      ]);
      expect(result.goalOutcome, GoalOutcome.allConfirmed);
    });
  });

  group('repeating a failed call', () {
    test('that provably changed nothing is refused', () async {
      await note('Groceries');
      final wrong = [
        call('update_note', {'item': 'Groceries'}),
      ];
      final result = await request('notes', 'change', [wrong, wrong, wrong]);
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.invalidArguments,
        notRun,
        notRun,
      ]);
      expect(loop.answers.last['error'], contains('already failed'));
    });

    test('that may work later is allowed once', () async {
      final tool = replace(
        'web_search',
        around: (_) async => throw const ToolTemporaryException('timeout'),
      );
      final search = [
        call('web_search', {'query': 'weather'}),
      ];
      final result = await request('research', 'read', [
        search,
        search,
        search,
      ]);
      expect(await loop.outcomesOf(result), [temporary, temporary, notRun]);
      expect(tool.runs, 2);
      expect(result.goalOutcome, GoalOutcome.notAchieved);
    });

    test('that works the second time leaves nothing open', () async {
      var isFirst = true;
      replace(
        'web_search',
        around: (_) async {
          if (!isFirst) return const ToolResult({'results': <Object>[]});
          isFirst = false;
          throw const ToolTemporaryException('timeout');
        },
      );
      final search = [
        call('web_search', {'query': 'weather'}),
      ];
      final result = await request('research', 'read', [search, search]);
      expect(await loop.outcomesOf(result), [temporary, succeeded]);
      expect(result.goalOutcome, GoalOutcome.lookedUp);
    });

    test('ends after three failures in a row, whatever the words', () async {
      var failures = 3;
      final tool = replace(
        'create_todo',
        around: (run) =>
            failures-- > 0 ? throw const ToolExecutionException('x') : run(),
      );
      final result = await request('todos', 'add', [
        for (final title in ['A', 'B', 'C', 'D'])
          [
            call('create_todo', {'title': title}),
          ],
      ]);
      expect(await loop.outcomesOf(result), [failed, failed, failed, notRun]);
      expect(tool.runs, 3);
      expect(loop.answers.last['error'], contains('3 times in a row'));
    });

    test('a success starts the count again', () async {
      var runs = 0;
      replace(
        'create_todo',
        around: (run) =>
            runs++ % 2 == 0 ? throw const ToolExecutionException('x') : run(),
      );
      final result = await request('todos', 'add', [
        for (var i = 0; i < 10; i++)
          [
            call('create_todo', {'title': 'To-do $i'}),
          ],
      ]);
      expect(
        (await loop.outcomesOf(result)).where((it) => it == notRun),
        isEmpty,
      );
      expect(await loop.rows('todo_items'), 5);
    });
  });

  group('after an unknown outcome', () {
    /// Saves, reports an error, and cannot be checked afterwards.
    _Tool savesAndBreaks(String name, {bool staysBroken = true}) {
      var ran = false;
      return replace(
        name,
        around: (run) async {
          await run();
          ran = true;
          throw StateError('broken');
        },
        check: (stored) {
          if (!ran) return stored();
          ran = staysBroken;
          throw StateError('unreadable');
        },
      );
    }

    test('nothing is added again, also under other words', () async {
      final tool = savesAndBreaks('create_todo');
      final result = await request('todos', 'add', [
        [milk],
        [milk],
        [
          call('create_todo', {'title': 'Buy milk'}),
        ],
      ]);
      expect(await loop.outcomesOf(result), [unknown, notRun, notRun]);
      expect(tool.runs, 1);
      expect(await loop.rows('todo_items'), 1);
      expect(loop.answers.last['error'], contains('may have been saved'));
      expect(result.goalOutcome, GoalOutcome.unverified);
    });

    test('a state that is there already is not set again', () async {
      await note('Trip');
      final tool = savesAndBreaks('update_note', staysBroken: false);
      final rename = [
        call('update_note', {'item': 'Trip', 'title': 'Travel'}),
      ];
      // By its id, because its name changed.
      final id =
          (await loop.container.read(notesServiceProvider).listActiveNotes())
              .single
              .id;
      final again = [
        call('update_note', {'item': id, 'title': 'Travel'}),
      ];
      loop.model
        ..calls([open('notes', 'change')])
        ..calls([call('list_notes')])
        ..calls(rename)
        ..calls(again)
        ..says('Renamed.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [succeeded, unknown, succeeded]);
      expect(tool.runs, 1);
      expect(result.goalOutcome, GoalOutcome.allConfirmed);
    });

    test('a state that is clearly not there may be set once more', () async {
      await note('Trip');
      var runs = 0;
      var checks = 0;
      replace(
        'update_note',
        around: (run) =>
            runs++ == 0 ? throw StateError('broken before saving') : run(),
        check: (stored) =>
            // Before the first run, after it, then the check before the second.
            checks++ == 1 ? throw StateError('unreadable') : stored(),
      );
      final rename = [
        call('update_note', {'item': 'Trip', 'title': 'Travel'}),
      ];
      final result = await request('notes', 'change', [rename, rename]);
      expect(await loop.outcomesOf(result), [unknown, succeeded]);
      expect(runs, 2);
      expect(await titles(), ['Travel']);
      expect(result.goalOutcome, GoalOutcome.allConfirmed);
    });

    test('a state that cannot be told is left alone', () async {
      await note('Trip');
      final id =
          (await loop.container.read(notesServiceProvider).listActiveNotes())
              .single
              .id;
      final tool = savesAndBreaks('update_note');
      final rename = [
        call('update_note', {'item': id, 'title': 'Travel'}),
      ];
      loop.model
        ..calls([open('notes', 'change')])
        ..calls([call('list_notes')])
        ..calls(rename)
        ..calls(rename)
        ..calls(rename)
        ..says('I am not sure.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [
        succeeded,
        unknown,
        unknown,
        notRun,
      ]);
      expect(tool.runs, 1);
      expect(result.goalOutcome, GoalOutcome.unverified);
    });
  });

  group('several calls in one turn', () {
    test('after a failure later changes wait, and lookups run', () async {
      await note('Groceries');
      await note('Trip');
      final travel = call('update_note', {'item': 'Trip', 'title': 'Travel'});
      final result = await request('notes', 'change', [
        [
          call('update_note', {'item': 'Groceries'}),
          travel,
          call('list_notes'),
        ],
        [travel],
      ]);
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.invalidArguments,
        notRun,
        succeeded,
        succeeded,
      ]);
      expect(await titles(), containsAll(['Groceries', 'Travel']));
      // The skipped change was made up for, the wrong one was not.
      expect(result.goalOutcome, GoalOutcome.partial);
    });

    test('also after a denial', () async {
      await note('Groceries');
      final result = await request('notes', 'delete', [
        [
          call('delete_note', {'item': 'Groceries'}),
          call('delete_note', {'item': 'Groceries', 'x': 1}),
        ],
      ], grant: ToolPermissionGrant.deny);
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.permissionDenied,
        notRun,
      ]);
      expect(result.goalOutcome, GoalOutcome.notAchieved);
    });
  });

  test('a category that could not be made is not left out quietly', () async {
    replace(
      'create_category',
      around: (_) async => throw const ToolExecutionException('x'),
    );
    final expense = {
      'kind': 'expense',
      'amount': 120,
      'currency': 'PHP',
      'occurred_at': '2026-12-27',
    };
    final result = await request('finances', 'add', [
      [
        call('create_category', {'name': 'Zebra', 'kind': 'expense'}),
      ],
      [
        call('create_transaction', {...expense, 'category': 'Zebra'}),
      ],
      [call('create_transaction', expense)],
    ]);
    expect(await loop.outcomesOf(result), [
      failed,
      ExecutionOutcome.invalidArguments,
      succeeded,
    ]);
    expect(result.goalOutcome, GoalOutcome.partial);
  });

  test('searching the web does not make a lookup outdated', () async {
    replace(
      'web_search',
      around: (_) async => const ToolResult({'results': <Object>[]}),
    );
    final result = await request('notes', 'read', [
      [call('list_notes')],
      [open('research', 'read')],
      [
        call('web_search', {'query': 'weather'}),
      ],
      [open('notes', 'read')],
      [call('list_notes')],
    ]);
    expect(await loop.outcomesOf(result), [
      succeeded,
      succeeded,
      ExecutionOutcome.alreadyDone,
    ]);
    expect(result.goalOutcome, GoalOutcome.lookedUp);
  });
}
