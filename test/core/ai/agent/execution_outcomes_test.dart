// What is stored about each call of a request, and what the model is told.
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_limits.dart';
import 'package:latentspace/core/ai/agent/agent_runner_models.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/agent_loop.dart';

/// Replaces a tool by one that fails with [error] before doing anything, and
/// whose effect cannot be checked.
class _Fails implements AgentTool {
  _Fails(this._tool, this._error);

  final AgentTool _tool;
  final Object _error;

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
  Map<String, Object?> get parameterSchema => _tool.parameterSchema;
  @override
  ToolAvailability get availability => _tool.availability;

  @override
  Future<ToolResult> execute(
    ToolContext context,
    Map<String, Object?> arguments,
  ) async => throw _error;
}

void main() {
  late AgentLoop loop;

  setUp(() async => loop = await AgentLoop.create());
  tearDown(() => loop.close());

  void failing(String name, Object error) {
    final changed = ToolRegistry();
    for (final tool in loop.tools.inOrder) {
      changed.register(tool.name == name ? _Fails(tool, error) : tool);
    }
    loop.tools = changed;
  }

  Future<void> note(String title) => loop.container
      .read(notesServiceProvider)
      .createNote(title: title, content: 'Body');

  // The first call starts the task, so the refusals after it are stored.
  final lookup = call('list_notes');

  test('a refused call is stored with its outcome and its reason', () async {
    await note('Trip one');
    await note('Trip two');
    loop.model
      ..calls([open('notes', 'change')])
      ..calls([lookup])
      ..calls([
        call('update_note', {'item': 'Trip', 'title': 'x', 'step': 'Rename'}),
      ])
      ..calls([
        call('update_note', {'title': 'x'}),
      ])
      ..calls([
        call('create_note', {'content': 'x'}),
      ])
      ..calls([call('send_mail')])
      ..says('I could not do it.');
    final result = await loop.run();
    final calls = await loop.callsOf(result);

    expect(await loop.outcomesOf(result), [
      ExecutionOutcome.succeeded,
      ExecutionOutcome.unclearTarget,
      ExecutionOutcome.invalidArguments,
      ExecutionOutcome.unavailable,
      ExecutionOutcome.unavailable,
    ]);
    expect(calls[1].argumentsJson, isNot(contains('step')));
    expect(loop.resultOf(calls[1])['message'], contains('Trip'));
    for (final refused in calls.skip(1)) {
      expect(refused.errorDetails, contains('did not run'));
      expect(refused.completedAt, isNotNull);
    }
    final events = await loop.db.agentEventDao.getForTask(result.taskId);
    final own = events.where((event) => event.toolCallId == calls[1].id);
    expect(own.single.eventType, AgentEventType.toolFinished);
    expect(own.single.status, AgentEventStatus.failed);
    expect(own.single.metadataJson, contains('Rename'));
  });

  test('opening an area is no call of its own', () async {
    loop.model
      ..calls([open('notes', 'add')])
      ..calls([open('recipes', 'add')])
      ..calls([lookup])
      ..calls([open('settings', 'read')])
      ..says('Done.');
    expect(await loop.outcomesOf(await loop.run()), [
      ExecutionOutcome.succeeded,
    ]);
  });

  test('a denial is stored each time and asked only once', () async {
    await note('Trip');
    var asked = 0;
    final delete = call('delete_note', {'item': 'Trip'});
    loop.model
      ..calls([open('notes', 'delete')])
      ..calls([delete])
      ..calls([delete])
      ..says('You did not allow it.');
    final result = await loop.run(
      onPermission: (_) async {
        asked++;
        return ToolPermissionGrant.deny;
      },
    );
    expect(asked, 1);
    expect(await loop.outcomesOf(result), [
      ExecutionOutcome.permissionDenied,
      ExecutionOutcome.permissionDenied,
    ]);
    expect(
      (await loop.callsOf(result)).map((call) => call.approvalState),
      everyElement(ApprovalState.denied),
    );
  });

  test('a repeated success is already done', () async {
    final create = call('create_note', {'content': 'Milk'});
    loop.model
      ..calls([open('notes', 'add')])
      ..calls([create])
      ..calls([create])
      ..says('Saved.');
    final result = await loop.run();
    expect(await loop.outcomesOf(result), [
      ExecutionOutcome.succeeded,
      ExecutionOutcome.alreadyDone,
    ]);
    expect(await loop.rows('notes'), 1);
  });

  test('a call that a limit leaves out did not run', () async {
    loop.model
      ..calls([open('notes', 'add')])
      ..calls([
        call('create_note', {'content': 'One'}),
        call('create_note', {'content': 'Two'}),
      ])
      ..says('Only the first one.');
    final result = await loop.run(limits: const AgentLimits(actions: 1));
    expect(await loop.outcomesOf(result), [
      ExecutionOutcome.succeeded,
      ExecutionOutcome.notRun,
    ]);
    expect(await loop.rows('notes'), 1);
  });

  test('Stop during a permission question cancels the call', () async {
    await note('Trip');
    loop.model
      ..calls([open('notes', 'delete')])
      ..calls([
        call('delete_note', {'item': 'Trip'}),
      ]);
    final result = await loop.run(
      onPermission: (_) async {
        await loop.runner.cancelActiveTask();
        return ToolPermissionGrant.allowOnce;
      },
    );
    expect(result.status, AgentTaskStatus.cancelled);
    expect(await loop.outcomesOf(result), [ExecutionOutcome.cancelled]);
  });

  group('the model is told', () {
    test('that an unknown outcome must not be repeated', () async {
      failing('create_todo', StateError('disk'));
      loop.model
        ..calls([open('todos', 'add')])
        ..calls([
          call('create_todo', {'title': 'Milk'}),
        ])
        ..says('I do not know whether it was saved.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [ExecutionOutcome.outcomeUnknown]);
      expect(loop.answers.single, {
        'status': 'unknown',
        'error_code': 'outcome_unknown',
        'error': contains('Do not try it again'),
      });
    });

    test('that a temporary failure may work once more', () async {
      failing('web_search', const ToolTemporaryException('timeout'));
      loop.model
        ..calls([open('research', 'read')])
        ..calls([
          call('web_search', {'query': 'weather'}),
        ])
        ..says('There is no connection.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [
        ExecutionOutcome.temporaryFailure,
      ]);
      expect(loop.answers.single['status'], 'failed');
      expect(loop.answers.single['error'], contains('once more'));
    });
  });

  group('less than was asked is incomplete', () {
    Future<Confirmation?> confirmationOf(AgentRunResult result) async =>
        outcomeOf((await loop.callsOf(result)).single.resultJson)?.confirmation;

    test('a transaction without the category that was named', () async {
      loop.model
        ..calls([open('finances', 'add')])
        ..calls([
          call('create_transaction', {
            'kind': 'expense',
            'amount': 120,
            'currency': 'PHP',
            'category': 'Zebra',
            'occurred_at': '2026-12-27',
          }),
        ])
        ..says('Saved without a category.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [ExecutionOutcome.succeeded]);
      expect(await confirmationOf(result), Confirmation.incomplete);
      expect(loop.answers.single['remark'], contains('Zebra'));
    });

    test('a memory that was already there is not', () async {
      final save = call('save_memory', {
        'kind': 'preference',
        'value': 'Likes tea',
      });
      for (var i = 0; i < 2; i++) {
        loop.model
          ..calls([open('memory', 'add')])
          ..calls([save])
          ..says('Saved.');
      }
      await loop.run();
      expect(await confirmationOf(await loop.run()), Confirmation.confirmed);
      expect(await loop.rows('memory_items'), 1);
    });
  });

  group('an error inside a write saves nothing', () {
    test('neither the to-do nor the list it needed', () async {
      await loop.db.customStatement(
        'CREATE TRIGGER no_todos BEFORE INSERT ON todo_items '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      );
      loop.model
        ..calls([open('todos', 'add')])
        ..calls([
          call('create_todo', {'title': 'Milk', 'list': 'Shopping'}),
        ])
        ..says('That did not work.');
      final result = await loop.run();
      expect(await loop.outcomesOf(result), [ExecutionOutcome.executionFailed]);
      expect(await loop.rows('todo_items'), 0);
      expect(await loop.rows('todo_lists'), 0);
    });

    test('also when only reading it back fails', () async {
      for (final (table, domain, create) in [
        ('todo_items', 'todos', call('create_todo', {'title': 'Milk'})),
        (
          'reminders',
          'calendar',
          call('create_reminder', {
            'title': 'Call',
            'trigger_at': '2030-05-07T16:00',
          }),
        ),
        (
          'finance_goals',
          'goals',
          call('create_goal', {
            'name': 'Bike',
            'target_minor': 90000,
            'currency': 'PHP',
          }),
        ),
        (
          'finance_bills',
          'bills',
          call('create_bill', {
            'name': 'Rent',
            'amount': 900,
            'currency': 'PHP',
            'frequency': 'monthly',
            'due_on': '2030-05-07',
          }),
        ),
      ]) {
        await loop.db.customStatement(
          'CREATE TRIGGER unreadable_$table AFTER INSERT ON $table BEGIN '
          "UPDATE $table SET created_at = 'broken' WHERE id = NEW.id; END",
        );
        loop.model
          ..calls([open(domain, 'add')])
          ..calls([create])
          ..says('I could not save it.');
        final result = await loop.run();
        expect(await loop.outcomesOf(result), [
          ExecutionOutcome.executionFailed,
        ], reason: table);
        expect(await loop.rows(table), 0, reason: table);
      }
    });
  });
}
