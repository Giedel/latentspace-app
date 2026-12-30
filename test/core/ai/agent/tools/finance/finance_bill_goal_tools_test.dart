import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/finance_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

import 'finance_tool_test_context.dart';

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  AgentTool tool(String name) =>
      createFinanceTools(service).singleWhere((tool) => tool.name == name);

  Future<Map<String, Object?>> run(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) async =>
      (await tool(name).execute(const ToolContext(), arguments)).toJson();

  Future<void> isRefused<T>(String name, Map<String, Object?> arguments) =>
      expectToolError(
        () => tool(name).execute(const ToolContext(), arguments),
        throwsA(isA<T>()),
      );

  Future<String> rent() async =>
      (await run('create_bill', {
            'name': 'Rent',
            'amount_minor': 120000,
            'currency': 'USD',
            'frequency': 'monthly',
            'due_on': '2026-01-31',
          }))['id']!
          as String;

  test('a bill is created, listed, paid and deleted', () async {
    final id = await rent();
    final listed = await run('list_bills');
    expect(listed['count'], 1);
    expect(((listed['bills']! as List).single as Map)['due_on'], '2026-01-31');

    final paid = await run('pay_bill', {'id': id, 'paid_on': '2026-01-15'});
    expect(paid['paid'], isTrue);
    expect(paid['paid_due_on'], '2026-01-31');
    expect(paid['due_on'], '2026-02-28');
    expect(
      (await service.getTransaction('${paid['transaction_id']}'))?.amountMinor,
      120000,
    );

    expect(
      await (tool('delete_bill') as NamesTarget).targetName({'id': id}),
      'Rent',
    );
    expect((await run('delete_bill', {'id': id}))['deleted'], isTrue);
    await isRefused<ToolExecutionException>('pay_bill', {'id': id});
  });

  test('a bill changes only in what is given', () async {
    final id = await rent();
    final updated = await run('update_bill', {
      'id': id,
      'show_on_calendar': false,
    });
    expect(updated['show_on_calendar'], isFalse);
    expect(updated['amount_minor'], 120000);
    for (final arguments in [
      {'id': id},
      {'id': id, 'frequency': 'daily'},
      {'id': id, 'due_on': '2026-02-30'},
      {'id': id, 'show_on_calendar': 'yes'},
    ]) {
      await isRefused<ToolValidationException>('update_bill', arguments);
    }
  });

  test('money goes into a goal and out of it', () async {
    final id = (await run('create_goal', {
      'name': 'Trip',
      'target_minor': 1000,
      'currency': 'USD',
      'target_date': '2026-06-01',
    }))['id'];
    expect(
      (await run('add_to_goal', {
        'id': id,
        'amount_minor': 300,
      }))['saved_minor'],
      300,
    );
    expect(
      (await run('add_to_goal', {
        'id': id,
        'amount_minor': 100,
        'direction': 'take_out',
      }))['saved_minor'],
      200,
    );
    await isRefused<ToolValidationException>('add_to_goal', {
      'id': id,
      'amount_minor': 900,
      'direction': 'take_out',
    });
    final goals = (await run('list_goals'))['goals']! as List;
    expect((goals.single as Map)['target_date'], '2026-06-01');
  });

  test('bills and goals are found by name', () async {
    final id = await rent();
    for (final name in ['update_bill', 'pay_bill', 'delete_bill']) {
      final found = await (tool(name) as FindsTarget).findTargets('rent');
      expect(found.items.single, (id: id, label: 'Rent, due 2026-01-31'));
    }
  });

  test('the spending summary says what the figures mean', () async {
    final category = await service.createCategory(
      name: 'Food',
      kind: 'expense',
    );
    await service.createBudget(
      categoryId: category.id,
      amountMinor: 1850,
      currency: 'USD',
    );
    for (final (amount, day) in [
      (100, DateTime.utc(2025, 12, 1)),
      (150, DateTime.utc(2026, 1, 1)),
    ]) {
      await service.createTransaction(
        kind: 'expense',
        amountMinor: amount,
        currency: 'USD',
        categoryId: category.id,
        occurredAt: day,
      );
    }

    final result = await run('summarize_spending', {'month': '2026-01'});

    expect(result['insights'], [
      {
        'currency': 'USD',
        'earlier_months': [
          {'month': '2025-12', 'income_minor': 0, 'expense_minor': 100},
        ],
        'spending_change_percent_vs_same_days_last_month': 50,
        'safe_to_spend_per_day_minor': 100,
        'budget_left_minor': 1700,
        'days_left': 17,
        'spending_share_percent': {'Food': 100},
      },
    ]);
  });
}
