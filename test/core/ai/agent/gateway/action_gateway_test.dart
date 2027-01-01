import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/gateway/action_directory.dart';
import 'package:latentspace/core/ai/agent/gateway/action_gateway.dart';
import 'package:latentspace/core/ai/agent/gateway/action_values.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_registry.dart';
import 'package:latentspace/core/ai/agent/tools/tool_reversibility.dart';
import 'package:latentspace/core/ai/runtime/budget/inference_token_estimator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_turn.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late ToolRegistry registry;
  late ActionDirectory directory;
  late ActionGateway gateway;

  setUp(() {
    database = createTestDatabase();
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    registry = container.read(toolRegistryProvider);
    directory = ActionDirectory(registry);
    gateway = ActionGateway(
      directory,
      clock: () => DateTime(2026, 12, 28, 17, 40),
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  /// Each call is a model turn of its own.
  Future<GatewayDecision> call(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) {
    gateway.startTurn();
    return gateway.decide(
      InferenceToolCall(name: name, arguments: arguments),
      isShortened: (_) => false,
    );
  }

  Map<String, Object?> reply(GatewayDecision decision) =>
      (decision as GatewayReply).response;
  Future<Map<String, Object?>> open(
    String domain, [
    String action = 'add',
  ]) async =>
      reply(await call('inspectDomain', {'domain': domain, 'action': action}));
  List<String> declared() => [
    for (final tool in gateway.declarations) tool.name,
  ];

  const withFileAccess = ToolEnvironment(
    capabilities: {ToolCapability.fileSystem},
  );

  group('directory', () {
    test('what a tool declares fits its risk and how it is undone', () async {
      for (final tool in registry.all) {
        final ToolBehavior(:operation, :repeat) = tool.behavior;
        expect(
          operation.isChange,
          tool.reversibility != ToolReversibility.noSideEffects,
          reason: tool.name,
        );
        expect(
          operation.isLookup,
          repeat == RepeatEffect.reads,
          reason: tool.name,
        );
        expect(
          operation.isChange,
          tool.risk == ToolRisk.change || tool.risk == ToolRisk.destructive,
          reason: tool.name,
        );
        if (operation == ToolOperation.delete) {
          expect(tool.risk, ToolRisk.destructive, reason: tool.name);
        }
        if (operation == ToolOperation.add) {
          expect(repeat, RepeatEffect.adds, reason: tool.name);
        }
      }
    });

    test('puts every registry tool in exactly one domain', () async {
      final everything = ActionDirectory(registry, environment: withFileAccess);
      final listed = [
        for (final domain in everything.domains)
          for (final tool in domain.tools) tool.name,
      ]..sort();
      expect(listed, [for (final tool in registry.all) tool.name]);
    });

    test('offers files only when a workspace is available', () async {
      expect(directory.find('filesystem'), isNull);
      final withFiles = ActionDirectory(registry, environment: withFileAccess);
      expect(withFiles.find('filesystem'), isNotNull);
    });
  });

  group('open domain', () {
    test(
      'starts with lookups, then declares only what was opened last',
      () async {
        expect(declared().first, 'inspectDomain');
        expect(declared(), hasLength(7));
        for (final tool in directory.directLookups) {
          expect(tool.risk, ToolRisk.safe, reason: tool.name);
        }
        expect(await call('list_upcoming'), isA<ActionRequested>());
        expect(
          reply(await call('delete_note', {'id': 'a'}))['status'],
          'not_executed',
        );
        await open('calendar');
        expect(declared(), isNot(contains('delete_event')));
        expect(declared(), containsAll(['create_reminder', 'list_upcoming']));
        await open('notes');
        expect(declared(), contains('create_note'));
        expect(declared(), isNot(contains('create_reminder')));
      },
    );

    test(
      'a former page name from an older chat opens the renamed domain',
      () async {
        expect((await open('planner'))['status'], 'opened');
        expect(gateway.openDomain?.name, 'calendar');
        expect((await open('library'))['status'], 'opened');
        expect(gateway.openDomain?.name, 'notes');
      },
    );

    test(
      'tells the model to find the item itself before changing it',
      () async {
        expect(
          (await open('notes', 'delete'))['next'],
          contains('find the item'),
        );
        expect(
          (await open('notes', 'add'))['next'],
          isNot(contains('find the item')),
        );
      },
    );

    test(
      'a date range for expenses is offered only for reading them',
      () async {
        Iterable<Object?> filters() =>
            (gateway.declarations
                        .firstWhere((tool) => tool.name == 'list_transactions')
                        .parameters['properties']!
                    as Map)
                .keys;
        expect(filters(), ['step']);
        await open('finances', 'read');
        expect(filters(), containsAll(['from', 'to']));
        for (final action in ['change', 'delete']) {
          await open('finances', action);
          expect(filters(), ['step', 'limit']);
        }
      },
    );

    test('explains the domain, with dates worked out where needed', () async {
      final planner = await open('calendar');
      expect(planner['status'], 'opened');
      expect(
        planner['dates'],
        'Now is Monday 2026-12-28T17:40. Yesterday 2026-12-27. '
        'Tomorrow 2026-12-29. Next Tuesday 2026-12-29, Wednesday 2026-12-30, '
        'Thursday 2026-12-31, Friday 2027-01-01, Saturday 2027-01-02, '
        'Sunday 2027-01-03, Monday 2027-01-04. This week 2026-12-28 to 2027-01-03. '
        'Next week 2027-01-04 to 2027-01-10. This month 2026-12. '
        'Last month 2026-11. Write times as local time, e.g. '
        '2026-12-29T09:00.',
      );
      expect(await open('notes'), isNot(contains('dates')));
    });

    test('every tool is reachable through exactly its own action', () async {
      for (final domain in directory.domains) {
        for (final tool in domain.tools) {
          await open(domain.name, DomainAction.of(tool).name);
          gateway = ActionGateway(directory);
          await open(domain.name, DomainAction.of(tool).name);
          expect(declared(), contains(tool.name));
        }
      }
      expect((await open('notes', 'other'))['error'], contains('read'));
    });

    test('a to-do can also be finished after opening delete', () async {
      await open('todos', 'delete');
      expect(declared(), containsAll(['delete_todo', 'complete_todo']));
      expect(declared(), isNot(contains('update_todo')));
    });

    test('a wrong guess is accepted where only one action exists', () async {
      expect((await open('navigation', 'add'))['status'], 'opened');
      expect(declared(), contains('open_app_destination'));
    });

    test('says why a known area cannot be used', () async {
      for (final (name, reason) in [
        ('projects', 'This app has no projects.'),
        ('settings', 'Only the user can use Settings, on its page in the app.'),
        ('filesystem', contains('Filesystem cannot be used for this request.')),
      ]) {
        expect(await open(name), {'status': 'unavailable', 'error': reason});
      }
      expect(
        reply(await call('read_file', {'path': 'a'}))['status'],
        'unavailable',
      );
      expect(gateway.openDomain, isNull);
    });

    test(
      'rejects unknown domains and opens the others as often as needed',
      () async {
        expect((await open('recipes'))['status'], 'not_executed');
        expect(reply(await call('inspectDomain'))['status'], 'not_executed');
        for (final name in [
          'calendar',
          'notes',
          'calendar',
          'notes',
          'todos',
        ]) {
          expect((await open(name))['status'], 'opened');
        }
        expect(
          (await open('todos'))['status'],
          'opened',
          reason: 'already open',
        );
        expect((await open('finances'))['status'], 'opened');
        expect(gateway.openDomain?.name, 'finances');
      },
    );

    test(
      'every domain fits the budget with room for the conversation',
      () async {
        const estimator = InferenceTokenEstimator();
        final withFiles = ActionDirectory(
          registry,
          environment: withFileAccess,
        );
        for (final domain in withFiles.domains) {
          for (final action in domain.actions) {
            gateway = ActionGateway(withFiles);
            await open(domain.name, action.name);
            final size = [
              for (final tool in gateway.declarations)
                estimator.estimate(jsonEncode(tool.toJson())),
            ].reduce((a, b) => a + b);
            // Naming its step costs each function a little on top.
            final names = 20 * gateway.declarations.length;
            expect(
              size,
              lessThan(1000 + names),
              reason: '${domain.name} ${action.name}',
            );
          }
        }
      },
    );
  });

  group('actions', () {
    test('passes on a valid call without running it', () async {
      await open('notes');
      final decision =
          await call('create_note', {'content': 'Milk'}) as ActionRequested;
      expect(decision.toolName, 'create_note');
      expect(decision.arguments, {'content': 'Milk'});
      expect(await database.select(database.notes).get(), isEmpty);
    });

    test('names the right domain when the tool is not open', () async {
      expect(reply(await call('create_note'))['error'], contains('notes'));
      await open('calendar');
      expect(reply(await call('create_note'))['error'], contains('notes'));
      expect(reply(await call('drop_database'))['status'], 'not_executed');
    });

    test('says what is wrong and repeats the parameters', () async {
      await open('finances');
      final response = reply(
        await call('create_transaction', {'kind': 'gift', 'amount': 5}),
      );
      expect(response['status'], 'not_executed');
      expect(response['error'], contains('currency'));

      final missing = reply(await call('create_transaction', {'kind': 'gift'}));
      expect(missing['error'], contains('amount is required'));
      expect(missing['error'], contains('kind must be one of'));
      expect('$missing', isNot(contains('minor')));
      expect((missing['parameters']! as Map)['properties'], contains('amount'));
    });

    test('every call names its step, which no tool receives', () async {
      for (final tool in gateway.declarations) {
        expect(tool.parameters['required'], contains('step'));
      }
      final decision = await call('list_notes', {
        'step': 'Looking through your notes',
        'limit': 5,
      }) as ActionRequested;
      expect(decision.arguments, {'limit': 5});
      await open('notes');
      for (final tool in gateway.declarations) {
        expect(tool.parameters['required'], contains('step'));
      }
    });

    test('tells the model which code everyday currency words mean', () async {
      await open('finances');
      final tool = gateway.declarations.firstWhere(
        (tool) => tool.name == 'create_transaction',
      );
      final properties = tool.parameters['properties']! as Map;
      expect('${properties['currency']}', contains('PHP for pesos'));
      expect(tool.parameters['required'], isNot(contains('occurred_at')));
      final corrected = reply(
        await call('create_transaction', {
          'kind': 'expense',
          'amount': 5,
          'currency': 'pesos',
        }),
      );
      expect(corrected['error'], contains('PHP for pesos'));
    });

    test('converts decimal amounts by currency', () async {
      await open('finances');
      Future<Object?> minor(Object amount, String currency) async =>
          (await call('create_transaction', {
            'kind': 'expense',
            'amount': amount,
            'currency': currency,
            'occurred_at': '2026-12-28',
          }) as ActionRequested).arguments['amount_minor'];
      expect(await minor(12.5, 'usd'), 1250);
      expect(await minor(12, 'USD'), 1200);
      expect(await minor('1,200.05', 'USD'), 120005);
      expect(await minor(500, 'JPY'), 500);
      expect(await minor(500.0, 'JPY'), 500);
      expect(await minor(12.0, 'USD'), 1200);
      expect(await minor(0.29, 'EUR'), 29);
    });

    test('never guesses at unusable amounts', () async {
      Future<Map<String, Object?>> rejected(
        Map<String, Object?> arguments,
      ) async {
        // Each in a request of its own, because failures in a row are limited.
        gateway = ActionGateway(directory);
        await open('finances');
        return reply(
          await call('create_transaction', {
            'kind': 'expense',
            'currency': 'USD',
            'occurred_at': '2026-12-28',
            ...arguments,
          }),
        );
      }

      for (final amount in <Object>[-5, 0, 1.234, 'ten']) {
        final reply = await rejected({'amount': amount});
        expect(reply['status'], 'not_executed');
        expect(reply['error'], contains('amount'));
      }
      expect(
        (await rejected({'amount_minor': 5}))['error'],
        contains('use amount'),
      );
      await open('finances', 'change');
      expect(
        reply(
          await call('update_transaction', {'id': 'a', 'amount': 5}),
        )['error'],
        contains('currency'),
      );
    });
  });

  test('results show money and local times instead of raw values', () async {
    final at = DateTime(2026, 12, 29, 9);
    final result = ActionValues.resultForModel(now: DateTime(2026, 12, 29), {
      'amount_minor': 1250,
      'currency': 'USD',
      'trigger_at': at.toUtc().toIso8601String(),
      'due_at': null,
      'items': [
        {'at': at.toUtc().toIso8601String(), 'title': 'Meet at 2026Z'},
        {'spent_minor': 500, 'currency': 'JPY'},
      ],
    });
    expect(result['amount'], r'$12.50');
    expect(result, isNot(contains('amount_minor')));
    expect(result['trigger_at'], '2026-12-29T09:00');
    expect(result['due_at'], isNull);
    final items = result['items']! as List;
    expect(items[0], {
      'at': '2026-12-29T09:00',
      'title': 'Meet at 2026Z',
      'day': 'Tuesday, today',
    });
    expect((items[1] as Map)['spent'], '¥500');
  });
}
