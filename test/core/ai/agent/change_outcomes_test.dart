// Every tool that changes something, through the real step: what a success
// proves, and what an error before, during and after the write leaves behind.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_response.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/agent_tool_step.dart';
import 'package:latentspace/core/ai/agent/cancellation_manager.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/change_check.dart';
import 'package:latentspace/core/ai/agent/tools/tool_executor.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_outcome.dart';
import 'package:latentspace/core/ai/agent/tools/tool_permissions.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/agent_event_repository.dart';
import 'package:latentspace/core/database/repositories/agent_task_repository.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/memory/memory_models.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:uuid/uuid.dart';

import '../../../helpers/filesystem_tool_test_context.dart';
import '../../notifications/fake_notification_gateway.dart';

typedef _Args = Map<String, Object?>;

/// Runs [around] instead of the tool, which it gets as its argument.
class _Wrapped implements AgentTool {
  _Wrapped(this.tool, this.around);

  final AgentTool tool;
  final Future<ToolResult> Function(Future<ToolResult> Function() run) around;

  @override
  String get name => tool.name;
  @override
  String get description => tool.description;
  @override
  String get risk => tool.risk;
  @override
  ToolBehavior get behavior => tool.behavior;
  @override
  ToolReversibility get reversibility => tool.reversibility;
  @override
  _Args get parameterSchema => tool.parameterSchema;
  @override
  ToolAvailability get availability => tool.availability;

  @override
  Future<ToolResult> execute(ToolContext context, _Args arguments) =>
      around(() => tool.execute(context, arguments));
}

class _Checked extends _Wrapped implements ChecksChange {
  _Checked(super.tool, super.around, {this.check});

  /// Replaces reading the stored data.
  final Future<Object?> Function()? check;

  @override
  Future<Object?> stored(ToolContext context, _Args arguments) =>
      check?.call() ?? (tool as ChecksChange).stored(context, arguments);

  @override
  ChangeState compare(
    _Args arguments, {
    required Object? before,
    required Object? after,
    required ToolResult? result,
  }) => (tool as ChecksChange).compare(
    arguments,
    before: before,
    after: after,
    result: result,
  );
}

void main() {
  late FilesystemToolTestContext files;
  late AppDatabase db;
  late ProviderContainer container;
  late FakeNotificationGateway notifications;
  late AgentTask task;
  late AgentToolStep step;

  setUp(() async {
    files = await FilesystemToolTestContext.create();
    db = files.database;
    notifications = FakeNotificationGateway();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        notificationGatewayProvider.overrideWithValue(notifications),
      ],
    );
    await container.read(reminderNotificationServiceProvider).initialize();
    task = (await db.agentTaskDao.findById(files.taskId))!;
    final cancellation = CancellationManager()..begin();
    step = AgentToolStep(
      taskRepository: AgentTaskRepository(db.agentTaskDao),
      eventRepository: AgentEventRepository(db.agentEventDao),
      toolCallDao: db.agentToolCallDao,
      toolRegistry: container.read(toolRegistryProvider),
      cancellation: cancellation,
      uuid: const Uuid(),
    );
  });

  tearDown(() async {
    container.dispose();
    await files.dispose();
  });

  Future<AgentStepObservation> run(
    AgentTool tool,
    _Args arguments, {
    bool isIncomplete = false,
  }) {
    final registry = ToolRegistry()..register(tool);
    const policy = ToolPermissionPolicy(
      autoApproveRiskLevels: ToolRisk.all,
      explicitApprovalRiskLevels: {},
    );
    return step.run(
      AgentToolRun(
        task: task,
        attempt: 1,
        registry: registry,
        policy: policy,
        executor: ToolExecutor(registry: registry, policy: policy),
        taskApprovedTools: {},
        fileSystem: files.fileSystem,
        snapshots: files.snapshots,
        filesystemActions: files.filesystemActions,
        onPermissionRequest: null,
        onPermissionDecision: null,
      ),
      ToolCallResponse(
        toolName: tool.name,
        arguments: arguments,
        isIncomplete: isIncomplete,
      ),
    );
  }

  AgentTool toolNamed(String name) =>
      container.read(toolRegistryProvider).find(name)!;

  Future<({ExecutionOutcome outcome, Confirmation? confirmation})?>
  lastOutcome() async => outcomeOf(
    (await db.agentToolCallDao.getForTask(task.id)).last.resultJson,
  );

  /// Everything the user has, to compare before and after.
  Future<String> data() async => jsonEncode([
    for (final table in const [
      ...['notes', 'schedule_events', 'reminders', 'todo_items', 'todo_lists'],
      ...['finance_transactions', 'finance_categories', 'finance_budgets'],
      ...['finance_bills', 'finance_goals', 'memory_items'],
    ])
      for (final row
          in await db.customSelect('SELECT * FROM $table ORDER BY id').get())
        row.data.toString(),
    for (final entry in await files.fileSystem.list('', recursive: true))
      if (!entry.isDirectory)
        [
          entry.relativePath,
          await files.fileSystem.readText(entry.relativePath),
        ]
      else
        entry.relativePath,
  ]);

  final soon = DateTime.now().add(const Duration(days: 5));
  String at(int hour) =>
      '${soon.toIso8601String().substring(0, 10)}T${hour.toString().padLeft(2, '0')}:00';
  final day = at(0).substring(0, 10);

  // Each case prepares its item and returns the arguments of the call.
  final cases = <String, Future<_Args> Function()>{};
  var covered = <String>{};

  Future<String> note() async =>
      (await container
              .read(notesServiceProvider)
              .createNote(title: 'Trip', content: 'Body'))
          .id;
  Future<String> event({Duration? lead}) async =>
      (await container
              .read(schedulingServiceProvider)
              .createEvent(
                title: 'Dentist',
                startAt: DateTime.parse(at(9)),
                endAt: DateTime.parse(at(10)),
                reminderLead: lead,
              ))
          .id;
  Future<String> reminder() async =>
      (await container
              .read(schedulingServiceProvider)
              .createReminder(title: 'Call', triggerAt: DateTime.parse(at(9))))
          .id;
  Future<String> todo() async =>
      (await container
              .read(schedulingServiceProvider)
              .createTodo(title: 'Milk', dueAt: DateTime.parse(at(9))))
          .id;
  Future<String> list() async =>
      (await container.read(schedulingServiceProvider).createList('Shop')).id;
  Future<String> category() async =>
      (await container
              .read(financeServiceProvider)
              .createCategory(name: 'Food', kind: 'expense'))
          .id;
  Future<String> transaction() async =>
      (await container
              .read(financeServiceProvider)
              .createTransaction(
                kind: 'expense',
                amountMinor: 500,
                currency: 'PHP',
                occurredAt: soon,
              ))
          .id;
  Future<String> bill() async =>
      (await container
              .read(financeServiceProvider)
              .createBill(
                name: 'Rent',
                amountMinor: 900,
                currency: 'PHP',
                frequency: BillFrequency.monthly,
                dueOn: soon,
              ))
          .id;
  Future<String> goal() async =>
      (await container
              .read(financeServiceProvider)
              .createGoal(
                name: 'Bike',
                targetMinor: 9000,
                currency: 'PHP',
                savedMinor: 100,
              ))
          .id;
  Future<String> budget() async =>
      (await container
              .read(financeServiceProvider)
              .createBudget(
                categoryId: await category(),
                amountMinor: 900,
                currency: 'PHP',
              ))
          .id;
  Future<String> memory() async =>
      (await container
              .read(memoryServiceProvider)
              .contribute(
                MemoryContribution(
                  value: 'Likes tea',
                  kind: MemoryKind.preference,
                  workspaceId: files.workspaceId,
                  source: const MemorySource(
                    type: MemorySourceType.conversation,
                    label: 'Chat',
                  ),
                ),
              ))
          .item
          .id;

  cases.addAll({
    'create_note': () async => {
      'title': ' Plan ',
      'content': '# Plan\n- one\n- **two**',
    },
    'update_note': () async => {
      'id': await note(),
      'title': 'Travel',
      'content': 'New *text*',
      'pinned': true,
    },
    'delete_note': () async => {'id': await note()},
    'create_event': () async => {
      'title': 'Exam',
      'description': 'Room 4',
      'location': 'Hall',
      'start_at': at(9),
      'end_at': at(10),
      'color': 'rose',
      'recurrence_rule': 'FREQ=WEEKLY',
      'remind_minutes_before': 30,
    },
    'update_event': () async => {
      'id': await event(lead: const Duration(minutes: 10)),
      'title': 'Exam',
      'location': 'Hall',
      'start_at': '14:00',
      'remind_minutes_before': 60,
    },
    'delete_event': () async => {'id': await event()},
    'create_reminder': () async => {'title': 'Call', 'trigger_at': at(9)},
    'update_reminder': () async => {
      'id': await reminder(),
      'title': 'Phone',
      'trigger_at': '16:00',
    },
    'delete_reminder': () async => {'id': await reminder()},
    'create_todo': () async => {
      'title': 'Milk',
      'details': 'Two',
      'due_at': at(9),
      'list': 'Groceries',
    },
    'update_todo': () async => {
      'id': await todo(),
      'title': 'Oat milk',
      'remove': 'due_at',
      'list': 'Groceries',
      'is_done': true,
    },
    'complete_todo': () async => {'id': await todo()},
    'delete_todo': () async => {'id': await todo()},
    'create_todo_list': () async => {'name': 'Shop'},
    'rename_todo_list': () async => {'id': await list(), 'name': 'Market'},
    'delete_todo_list': () async => {'id': await list()},
    'create_category': () async => {'name': 'Food', 'kind': 'expense'},
    'update_category': () async => {'id': await category(), 'name': 'Meals'},
    'delete_category': () async => {'id': await category()},
    'create_transaction': () async => {
      'kind': 'expense',
      'amount_minor': 1250,
      'currency': 'PHP',
      'category_id': await category(),
      'note': 'Lunch',
      'occurred_at': day,
    },
    'update_transaction': () async => {
      'id': await transaction(),
      'amount_minor': 700,
      'note': 'Snack',
      'occurred_at': '2026-03-04',
    },
    'delete_transaction': () async => {'id': await transaction()},
    'create_budget': () async => {
      'category_id': await category(),
      'amount_minor': 5000,
      'currency': 'PHP',
    },
    'update_budget': () async => {'id': await budget(), 'amount_minor': 700},
    'delete_budget': () async => {'id': await budget()},
    'create_bill': () async => {
      'name': 'Water',
      'amount_minor': 300,
      'currency': 'PHP',
      'frequency': 'monthly',
      'due_on': day,
      'show_on_calendar': false,
    },
    'update_bill': () async => {
      'id': await bill(),
      'name': 'Flat',
      'frequency': 'yearly',
      'due_on': '2027-08-09',
    },
    'pay_bill': () async => {'id': await bill(), 'paid_on': '2026-03-04'},
    'delete_bill': () async => {'id': await bill()},
    'create_goal': () async => {
      'name': 'Trip',
      'target_minor': 9000,
      'currency': 'PHP',
      'saved_minor': 50,
      'target_date': day,
    },
    'update_goal': () async => {
      'id': await goal(),
      'name': 'E-bike',
      'target_minor': 9900,
    },
    'add_to_goal': () async => {
      'id': await goal(),
      'amount_minor': 40,
      'direction': 'take_out',
    },
    'delete_goal': () async => {'id': await goal()},
    'save_memory': () async => {'value': ' Likes  tea ', 'kind': 'preference'},
    'correct_memory': () async => {
      'id': await memory(),
      'value': 'Likes coffee',
    },
    'delete_memory': () async => {'id': await memory()},
    'create_file': () async => {
      'path': 'a/b.txt',
      'content': 'Hi',
      'create_parents': true,
    },
    'edit_file': () async {
      await files.fileSystem.writeText('a.txt', 'one two');
      return {'path': 'a.txt', 'old_text': 'two', 'new_text': 'three'};
    },
    'organize_files': () async {
      await files.fileSystem.writeText('a.txt', 'one');
      return {'operation': 'move', 'source': 'a.txt', 'destination': 'b.txt'};
    },
  });

  test('there is a case for every tool that changes something', () {
    covered = {
      for (final tool in container.read(toolRegistryProvider).all)
        if (tool.behavior.operation.isChange) tool.name,
    };
    expect(cases.keys.toSet(), covered);
    for (final name in covered) {
      expect(toolNamed(name), isA<ChecksChange>(), reason: name);
    }
  });

  for (final MapEntry(key: name, value: prepare) in cases.entries) {
    group(name, () {
      test('is confirmed when everything it asked for is stored', () async {
        final arguments = await prepare();
        final before = await data();
        final observation = await run(toolNamed(name), arguments);

        expect(observation.outcome, ExecutionOutcome.succeeded);
        expect(await lastOutcome(), (
          outcome: ExecutionOutcome.succeeded,
          confirmation: Confirmation.confirmed,
        ));
        expect(await data(), isNot(before));
      });

      test('an error before the write changed nothing', () async {
        final arguments = await prepare();
        final before = await data();
        final observation = await run(
          _Checked(toolNamed(name), (_) => throw StateError('before')),
          arguments,
        );

        expect(observation.outcome, ExecutionOutcome.executionFailed);
        expect((await lastOutcome())?.confirmation, isNull);
        expect(await data(), before);
      });

      test('an error during the write changed nothing', () async {
        final arguments = await prepare();
        final before = await data();
        final isFile = name.endsWith('_file') || name.endsWith('_files');
        final observation = await run(
          _Checked(
            toolNamed(name),
            // A file tool reports it itself: the mutation never happens.
            (execute) => isFile
                ? throw const ToolExecutionException('disk')
                : db.transaction(() async {
                    await execute();
                    throw StateError('during');
                  }),
          ),
          arguments,
        );

        expect(observation.outcome, ExecutionOutcome.executionFailed);
        expect(await data(), before);
      });

      test('an error after the write is found out', () async {
        final arguments = await prepare();
        late final String saved;
        final observation = await run(
          _Checked(toolNamed(name), (execute) async {
            await execute();
            saved = await data();
            throw StateError('after');
          }),
          arguments,
        );

        expect(observation.outcome, ExecutionOutcome.succeeded);
        // Nobody knows then whether an alert was set.
        final hasAlert =
            name.endsWith('_reminder') && name != 'delete_reminder' ||
            arguments.containsKey('remind_minutes_before');
        expect(
          (await lastOutcome())?.confirmation,
          hasAlert ? Confirmation.incomplete : Confirmation.confirmed,
        );
        expect(observation.output['notice'], contains('reported an error'));
        expect(await data(), saved);
      });

      test('an error that cannot be checked stays unknown', () async {
        final arguments = await prepare();
        var reads = 0;
        final observation = await run(
          _Checked(toolNamed(name), (execute) async {
            await execute();
            throw StateError('after');
          }, check: () async => reads++ == 0 ? null : throw StateError('read')),
          arguments,
        );

        expect(observation.outcome, ExecutionOutcome.outcomeUnknown);
        expect(observation.output['error'], contains('not known'));
      });
    });
  }

  group('confirmation', () {
    test('a tool that cannot be checked is never confirmed', () async {
      await run(_Wrapped(toolNamed('create_note'), (execute) => execute()), {
        'content': 'Hi',
      });
      expect((await lastOutcome())?.confirmation, Confirmation.unconfirmed);

      final failed = await run(
        _Wrapped(toolNamed('create_note'), (_) => throw StateError('x')),
        {'content': 'Hi'},
      );
      expect(failed.outcome, ExecutionOutcome.outcomeUnknown);
    });

    test('a claim of the tool that the data does not show', () async {
      await run(
        _Checked(
          toolNamed('create_note'),
          (_) async => const ToolResult({'created': true}),
        ),
        {'content': 'Hi'},
      );
      expect((await lastOutcome())?.confirmation, Confirmation.unconfirmed);
    });

    test('a value that is stored differently', () async {
      final tool = toolNamed('create_todo');
      await run(
        _Checked(tool, (execute) async {
          final result = await execute();
          await db.customStatement("UPDATE todo_items SET title = 'Other'");
          return result;
        }),
        {'title': 'Milk'},
      );
      expect((await lastOutcome())?.confirmation, Confirmation.incomplete);
    });

    test('a part that was left out before the call', () async {
      await run(toolNamed('create_note'), {
        'content': 'Hi',
      }, isIncomplete: true);
      expect((await lastOutcome())?.confirmation, Confirmation.incomplete);
    });

    test('a memory that was already there counts as saved', () async {
      await memory();
      final observation = await run(toolNamed('save_memory'), {
        'value': 'Likes tea',
        'kind': 'preference',
      });
      expect(observation.output['outcome'], 'duplicate');
      expect((await lastOutcome())?.confirmation, Confirmation.confirmed);
    });

    for (final (situation, prepare) in <(String, void Function())>[
      (
        'notifications are off',
        () => notifications
          ..permissionGranted = false
          ..grantOnRequest = false,
      ),
      (
        'the platform reports an error',
        () => notifications.scheduleError = StateError('alarm'),
      ),
    ]) {
      test('a reminder is incomplete when $situation', () async {
        prepare();
        final observation = await run(toolNamed('create_reminder'), {
          'title': 'Call',
          'trigger_at': at(9),
        });
        expect(observation.outcome, ExecutionOutcome.succeeded);
        expect(observation.output['alert_notice'], contains('Tell the user'));
        expect((await lastOutcome())?.confirmation, Confirmation.incomplete);
      });
    }

    test('renaming a reminder does not ask for an alert', () async {
      final id = await reminder();
      notifications
        ..permissionGranted = false
        ..grantOnRequest = false;
      await run(toolNamed('update_reminder'), {'id': id, 'title': 'Phone'});
      expect((await lastOutcome())?.confirmation, Confirmation.confirmed);
    });
  });

  test('a change by somebody else is not taken for this one', () async {
    final id = await todo();
    final observation = await run(
      _Checked(toolNamed('update_todo'), (_) async {
        await container
            .read(schedulingServiceProvider)
            .updateTodo(id, title: 'Bread');
        throw StateError('x');
      }),
      {'id': id, 'title': 'Oat milk'},
    );
    expect(observation.outcome, ExecutionOutcome.outcomeUnknown);
  });
}
