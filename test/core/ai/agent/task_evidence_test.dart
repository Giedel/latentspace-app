// The rules of "Goal outcome" and "What the user sees" in AGENT_ENGINE.md, row
// by row, without a model, a tool or a database.
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/task_evidence.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/application_knowledge/application_knowledge_models.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/features/chat/widgets/activity_disclosure.dart';
import 'package:latentspace/features/history/providers/history_providers.dart';

const _notes = ApplicationAreaId.notes;
const _behaviors = {
  'create_note': ToolBehavior(_notes, ToolOperation.add, RepeatEffect.adds),
  'update_note': ToolBehavior(_notes, ToolOperation.change, RepeatEffect.sets),
  'delete_note': ToolBehavior(_notes, ToolOperation.delete, RepeatEffect.sets),
  'read_note': ToolBehavior(_notes, ToolOperation.read, RepeatEffect.reads),
  'open_page': ToolBehavior(
    ApplicationAreaId.settings,
    ToolOperation.navigate,
    RepeatEffect.sets,
  ),
};

const _succeeded = ExecutionOutcome.succeeded;
const _confirmed = Confirmation.confirmed;

CallEvidence _call(
  String tool,
  ExecutionOutcome? outcome, {
  Confirmation? confirmation,
  Map<String, Object?> arguments = const {},
  Map<String, Object?>? asked,
  Set<String> rejected = const {},
  Set<String> offered = const {},
}) => CallEvidence(
  tool: tool,
  behavior: _behaviors[tool],
  arguments: arguments,
  asked: asked,
  outcome: outcome,
  confirmation: confirmation,
  rejected: rejected,
  offered: offered,
);

CallEvidence _saved(
  String tool, [
  Map<String, Object?> arguments = const {'title': 'A'},
]) => _call(tool, _succeeded, confirmation: _confirmed, arguments: arguments);

CallEvidence _read([String id = '1']) =>
    _call('read_note', _succeeded, arguments: {'id': id});

void main() {
  const add = (area: 'notes', action: DomainAction.add);
  const change = (area: 'notes', action: DomainAction.change);

  GoalOutcome judge(
    List<CallEvidence> calls, {
    Set<ChangeIntent> opened = const {},
    bool isFinished = true,
  }) => TaskEvidence(
    opened: opened,
    calls: calls,
  ).goalOutcome(isFinished: isFinished);

  final failedRead = _call('read_note', ExecutionOutcome.executionFailed);
  final failedAdd = _call(
    'create_note',
    ExecutionOutcome.executionFailed,
    arguments: {'title': 'B'},
  );

  group('a change was intended', () {
    for (final (why, outcome, opened, calls) in [
      (
        'an unknown outcome comes before everything else',
        GoalOutcome.unverified,
        {add},
        [
          _saved('create_note'),
          failedAdd,
          _call('update_note', ExecutionOutcome.outcomeUnknown),
        ],
      ),
      (
        'a call that never finished is unknown',
        GoalOutcome.unverified,
        {add},
        [_call('create_note', null)],
      ),
      (
        'a success that nothing confirms',
        GoalOutcome.unverified,
        {add},
        [
          _call(
            'create_note',
            _succeeded,
            confirmation: Confirmation.unconfirmed,
          ),
        ],
      ),
      ('only opened', GoalOutcome.noChange, {add}, <CallEvidence>[]),
      (
        'a lookup or a page is no change',
        GoalOutcome.noChange,
        {add},
        [_read(), _call('open_page', _succeeded)],
      ),
      (
        'every change was refused or failed',
        GoalOutcome.notAchieved,
        {add},
        [
          failedAdd,
          _call('create_note', ExecutionOutcome.permissionDenied),
          _call('create_note', ExecutionOutcome.invalidArguments),
        ],
      ),
      (
        'a change without opening an area counts as intended',
        GoalOutcome.notAchieved,
        <ChangeIntent>{},
        [_call('create_note', ExecutionOutcome.unavailable)],
      ),
      (
        'a part of the change is missing',
        GoalOutcome.partial,
        {add},
        [
          _call(
            'create_note',
            _succeeded,
            confirmation: Confirmation.incomplete,
          ),
        ],
      ),
      (
        'one of two changes failed',
        GoalOutcome.partial,
        {add},
        [_saved('create_note'), failedAdd],
      ),
      (
        'a lookup failed',
        GoalOutcome.partial,
        {add},
        [failedRead, _saved('create_note')],
      ),
      (
        'another intended change was not made',
        GoalOutcome.partial,
        {add, change},
        [_saved('create_note')],
      ),
      (
        'a denial is never made up for',
        GoalOutcome.partial,
        {add},
        [
          _call(
            'create_note',
            ExecutionOutcome.permissionDenied,
            arguments: {'title': 'A'},
          ),
          _saved('create_note'),
        ],
      ),
      (
        'everything that was tried is confirmed',
        GoalOutcome.allConfirmed,
        {add, change},
        [_read(), _saved('create_note'), _saved('update_note')],
      ),
      (
        'repeating what was done changes nothing',
        GoalOutcome.allConfirmed,
        {add},
        [
          _saved('create_note'),
          _call(
            'create_note',
            ExecutionOutcome.alreadyDone,
            arguments: {'title': 'A'},
          ),
        ],
      ),
    ]) {
      test('${outcome.wire}: $why', () {
        expect(judge(calls, opened: opened), outcome);
      });
    }

    test('partial: the assistant did not finish', () {
      expect(
        judge([_saved('create_note')], opened: {add}, isFinished: false),
        GoalOutcome.partial,
      );
      expect(judge([], opened: {add}, isFinished: false), GoalOutcome.noChange);
    });
  });

  group('no change was intended', () {
    final page = _call('open_page', _succeeded);
    for (final (why, outcome, calls) in [
      ('a page was opened', GoalOutcome.allConfirmed, [_read(), page]),
      ('something was looked up', GoalOutcome.lookedUp, [_read()]),
      ('one lookup failed', GoalOutcome.partial, [_read(), failedRead]),
      ('a page, but a lookup failed', GoalOutcome.partial, [page, failedRead]),
      ('no lookup worked', GoalOutcome.notAchieved, [failedRead]),
      (
        'an unknown function',
        GoalOutcome.notAchieved,
        [_call('send_mail', ExecutionOutcome.unavailable)],
      ),
    ]) {
      test('${outcome.wire}: $why', () => expect(judge(calls), outcome));
    }

    test('partial: the assistant did not finish', () {
      expect(judge([_read()], isFinished: false), GoalOutcome.partial);
      expect(judge([page], isFinished: false), GoalOutcome.partial);
    });
  });

  group('a failed call is made up for', () {
    bool settles(CallEvidence failed, CallEvidence later) =>
        TaskEvidence(calls: [failed, later]).unsettled.isEmpty;

    final invalid = _call(
      'create_note',
      ExecutionOutcome.invalidArguments,
      arguments: {'title': 'A', 'at': 'x'},
      rejected: {'at'},
    );

    test('by correcting only what was wrong', () {
      CallEvidence later(Map<String, Object?> asked) => _call(
        'create_note',
        _succeeded,
        confirmation: _confirmed,
        arguments: const {'translated': true},
        asked: asked,
      );
      expect(settles(invalid, later({'title': 'A', 'at': 'y'})), isTrue);
      expect(settles(invalid, later({'title': 'A '})), isTrue);
      expect(settles(invalid, later({'title': 'A', 'note': ''})), isTrue);
      expect(settles(invalid, later({'title': 'B', 'at': 'y'})), isFalse);
      expect(
        settles(invalid, later({'title': 'A', 'at': 'y', 'color': 'red'})),
        isFalse,
      );
    });

    test('by choosing one of the offered items', () {
      final unclear = _call(
        'update_note',
        ExecutionOutcome.unclearTarget,
        arguments: {'item': 'Trip', 'title': 'x'},
        offered: {'1', '2'},
      );
      CallEvidence later(String id, {String title = 'x'}) => _call(
        'update_note',
        _succeeded,
        confirmation: _confirmed,
        arguments: {'id': id, 'title': title},
        asked: {'item': id, 'title': title},
      );
      expect(settles(unclear, later('2')), isTrue);
      expect(settles(unclear, later('3')), isFalse);
      expect(settles(unclear, later('2', title: 'y')), isFalse);
    });

    test('by the same call, except after a denial', () {
      for (final outcome in ExecutionOutcome.values) {
        if (outcome == _succeeded || outcome == ExecutionOutcome.alreadyDone) {
          continue;
        }
        final failed = _call(
          'create_note',
          outcome,
          arguments: {'title': 'A', 'amount': 5},
        );
        expect(
          settles(failed, _saved('create_note', {'amount': 5.0, 'title': 'A'})),
          outcome != ExecutionOutcome.permissionDenied,
          reason: outcome.wire,
        );
        expect(
          settles(failed, _saved('create_note', {'title': 'B', 'amount': 5})),
          isFalse,
          reason: outcome.wire,
        );
      }
    });

    test('by calling a function properly once its area is open', () {
      final early = _call(
        'create_note',
        ExecutionOutcome.unavailable,
        arguments: {'title': 'A', 'text': 'x'},
      );
      expect(
        settles(early, _saved('create_note', {'title': 'A', 'content': 'x'})),
        isTrue,
      );
      expect(settles(early, _saved('create_note', {'title': 'B'})), isFalse);
      expect(settles(early, _saved('create_note', {'content': 'x'})), isFalse);
    });

    test('only by a later call that is done itself, of the same tool', () {
      expect(
        TaskEvidence(
          calls: [
            _saved('create_note', {'title': 'A'}),
            invalid,
          ],
        ).unsettled,
        [invalid],
      );
      for (final confirmation in [
        Confirmation.incomplete,
        Confirmation.unconfirmed,
      ]) {
        final later = _call(
          'create_note',
          _succeeded,
          confirmation: confirmation,
          arguments: {'title': 'A'},
        );
        expect(settles(invalid, later), isFalse, reason: confirmation.name);
      }
      expect(settles(invalid, _saved('update_note')), isFalse);
      expect(settles(failedRead, _call('read_note', _succeeded)), isTrue);
    });
  });

  test('the wrong arguments are read from the problem', () {
    const known = ['title', 'start_at', 'amount', 'remove', 'due_at', 'id'];
    expect(rejectedArguments('start_at needs the date too', known), {
      'start_at',
    });
    expect(
      rejectedArguments('remove must be one of: due_at, title; amount is', [
        ...known,
      ]),
      {'remove', 'amount'},
      reason: 'allowed values are no names',
    );
    expect(rejectedArguments('id is required', known), {'id', 'item'});
    expect(rejectedArguments('It was rejected', known), isEmpty);
  });

  group('what the user sees', () {
    AgentTask task(String status, String? goal) => AgentTask(
      id: '1',
      userRequest: 'x',
      status: status,
      goalOutcome: goal,
      attemptCount: 1,
      validationStatus: 'not_required',
      createdAt: DateTime(2026),
    );
    final denied = AgentToolCall(
      id: '1',
      taskId: '1',
      attemptNumber: 1,
      toolName: 'x',
      argumentsJson: '{}',
      riskLevel: 'safe',
      approvalState: ApprovalState.denied,
      startedAt: DateTime(2026),
    );
    const completed = AgentTaskStatus.completed;
    const failed = AgentTaskStatus.failed;
    const unsure = 'Could not be confirmed';
    const expected = <(String, String?), String>{
      (completed, 'all_confirmed'): 'Worked for 8s',
      (completed, 'looked_up'): 'Looked up in 8s',
      (completed, 'no_change'): 'Nothing changed yet',
      (completed, 'partial'): 'Partly done',
      (completed, 'not_achieved'): 'Not done',
      (completed, 'unverified'): unsure,
      (completed, 'from_a_newer_version'): unsure,
      (completed, null): 'Worked for 8s',
      (failed, 'all_confirmed'): unsure,
      (failed, 'looked_up'): unsure,
      (failed, 'no_change'): 'Not finished',
      (failed, 'partial'): 'Partly done',
      (failed, 'not_achieved'): 'Not done',
      (failed, 'unverified'): unsure,
      (failed, 'from_a_newer_version'): unsure,
      (failed, null): 'Not finished',
      (AgentTaskStatus.cancelled, null): 'Stopped',
      (AgentTaskStatus.interrupted, null): 'Interrupted',
    };

    String label(
      String status,
      String? goal, {
      bool isDenied = false,
      Duration? elapsed = const Duration(seconds: 8),
    }) => finishedActivityLabel(
      status,
      [if (isDenied) denied],
      goalOutcome: goal,
      elapsed: elapsed,
    );

    test('has one line for every combination', () {
      for (final status in [completed, failed]) {
        for (final goal in GoalOutcome.values) {
          expect(expected, contains((status, goal.wire)));
        }
      }
      for (final MapEntry(key: (status, goal), value: line)
          in expected.entries) {
        expect(label(status, goal), line, reason: '$status, $goal');
      }
    });

    test('a denied step is "Skipped" only for a task nobody judged', () {
      expect(label(completed, null, isDenied: true), 'Skipped');
      expect(label(completed, 'not_achieved', isDenied: true), 'Not done');
      expect(label(failed, null, isDenied: true), 'Not finished');
    });

    test('without a time', () {
      expect(label(completed, 'all_confirmed', elapsed: null), 'Done');
      expect(label(completed, 'looked_up', elapsed: null), 'Looked up');
      expect(label(completed, null, elapsed: null), 'Done');
    });

    test('history leaves out only a question back', () {
      bool isListed(String status, String? goal) =>
          isInHistory(task(status, goal));
      for (final (status, goal) in expected.keys) {
        expect(
          isListed(status, goal),
          (status, goal) != (completed, 'no_change'),
          reason: '$status, $goal',
        );
      }
    });
  });
}
