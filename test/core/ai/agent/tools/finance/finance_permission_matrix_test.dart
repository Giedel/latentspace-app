import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/finance_tools.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';

import 'finance_tool_test_context.dart';

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  /// Every stored finance row as text, including soft-deleted rows.
  Future<String> snapshot() async {
    final categories = await database.select(database.financeCategories).get();
    final transactions = await database
        .select(database.financeTransactions)
        .get();
    final budgets = await database.select(database.financeBudgets).get();
    return [
      ...categories.map((row) => 'category:$row'),
      ...transactions.map((row) => 'transaction:$row'),
      ...budgets.map((row) => 'budget:$row'),
      for (final row in await database.select(database.financeBills).get())
        'bill:$row',
      for (final row in await database.select(database.financeGoals).get())
        'goal:$row',
    ].join('\n');
  }

  Future<Map<String, Map<String, Object?>>> seed() async {
    final withRecords = await service.createCategory(
      name: 'With records',
      kind: 'expense',
    );
    final freeCategory = await service.createCategory(
      name: 'Free category',
      kind: 'expense',
    );
    final secondBudgetCategory = await service.createCategory(
      name: 'Second budget',
      kind: 'expense',
    );
    final toRename = await service.createCategory(
      name: 'To rename',
      kind: 'expense',
    );
    final firstTransaction = await service.createTransaction(
      kind: 'expense',
      amountMinor: 1000,
      currency: 'USD',
      categoryId: withRecords.id,
      occurredAt: DateTime.utc(2026, 1, 5),
    );
    final secondTransaction = await service.createTransaction(
      kind: 'expense',
      amountMinor: 2000,
      currency: 'USD',
      occurredAt: DateTime.utc(2026, 1, 6),
    );
    final firstBudget = await service.createBudget(
      categoryId: withRecords.id,
      amountMinor: 5000,
      currency: 'USD',
    );
    final secondBudget = await service.createBudget(
      categoryId: secondBudgetCategory.id,
      amountMinor: 9000,
      currency: 'USD',
    );

    Future<FinanceBill> bill(String name) => service.createBill(
      name: name,
      amountMinor: 100,
      currency: 'USD',
      frequency: BillFrequency.monthly,
      dueOn: now,
    );
    Future<FinanceGoal> goal(String name) =>
        service.createGoal(name: name, targetMinor: 1000, currency: 'USD');

    return {
      'create_transaction': {
        'kind': 'income',
        'amount_minor': 500,
        'currency': 'EUR',
        'occurred_at': '2026-02-01',
      },
      'update_transaction': {'id': firstTransaction.id, 'amount_minor': 1500},
      'delete_transaction': {'id': secondTransaction.id},
      'create_budget': {
        'category_id': freeCategory.id,
        'amount_minor': 1000,
        'currency': 'USD',
      },
      'update_budget': {'id': firstBudget.id, 'amount_minor': 6000},
      'delete_budget': {'id': secondBudget.id},
      'create_category': {'name': 'Created', 'kind': 'income'},
      'update_category': {'id': toRename.id, 'name': 'Renamed'},
      'delete_category': {'id': withRecords.id},
      'create_bill': {
        'name': 'New bill',
        'amount_minor': 100,
        'currency': 'USD',
        'frequency': 'weekly',
        'due_on': '2026-02-01',
      },
      'update_bill': {'id': (await bill('A')).id, 'name': 'Renamed bill'},
      'pay_bill': {'id': (await bill('Paid bill')).id},
      'delete_bill': {'id': (await bill('Gone bill')).id},
      'create_goal': {
        'name': 'New goal',
        'target_minor': 100,
        'currency': 'USD',
      },
      'update_goal': {'id': (await goal('B')).id, 'name': 'Renamed goal'},
      'add_to_goal': {'id': (await goal('Fed goal')).id, 'amount_minor': 5},
      'delete_goal': {'id': (await goal('Gone goal')).id},
    };
  }

  test('the matrix covers every finance write tool', () async {
    final cases = await seed();
    final writeNames = createFinanceTools(service)
        .where((tool) => tool.risk != ToolRisk.safe)
        .map((tool) => tool.name)
        .toSet();

    expect(cases.keys.toSet(), writeNames);
  });

  for (final state in [ApprovalState.notRequired, ApprovalState.denied]) {
    test(
      'unapproved writes ($state) are blocked and perform no write',
      () async {
        final cases = await seed();
        final before = await snapshot();
        final executor = financeExecutor();

        for (final entry in cases.entries) {
          await expectLater(
            executor.execute(
              toolName: entry.key,
              arguments: entry.value,
              context: const ToolContext(),
              approvalState: state,
            ),
            throwsA(isA<ToolPermissionException>()),
            reason: entry.key,
          );
          expect(await snapshot(), before, reason: entry.key);
        }
      },
    );
  }

  test('approved writes are performed', () async {
    final cases = await seed();
    final executor = financeExecutor();

    for (final entry in cases.entries) {
      await executor.execute(
        toolName: entry.key,
        arguments: entry.value,
        context: const ToolContext(),
        approvalState: ApprovalState.approved,
      );
    }

    final transactions = await database.financeTransactionDao
        .getActiveTransactions();
    expect(
      transactions.where(
        (row) => row.kind == 'income' && row.currency == 'EUR',
      ),
      hasLength(1),
    );
    expect(
      transactions.singleWhere((row) => row.amountMinor == 1500),
      isNotNull,
    );
    final categories = await database.financeCategoryDao.getActiveCategories();
    expect(categories.map((row) => row.name), contains('Renamed'));
    expect(categories.map((row) => row.name), contains('Created'));
    expect(categories.map((row) => row.name), isNot(contains('With records')));
    // `delete_category` soft-deletes the category's budget too, so only the
    // budget created for the free category stays active.
    final budgets = await database.financeBudgetDao.getActiveBudgets();
    expect(budgets, hasLength(1));
    expect(budgets.single.amountMinor, 1000);
    final bills = await service.listActiveBills();
    expect(
      bills.map((row) => row.name),
      unorderedEquals(['New bill', 'Renamed bill', 'Paid bill']),
    );
    expect(transactions.map((row) => row.note), contains('Paid bill'));
    final goals = await service.listActiveGoals();
    expect(
      {for (final row in goals) row.name: row.savedMinor},
      {'New goal': 0, 'Renamed goal': 0, 'Fed goal': 5},
    );
  });

  test('safe reads run without approval under the default policy', () async {
    final executor = financeExecutor();

    for (final name in [
      'list_finance_categories',
      'list_transactions',
      'list_budgets',
      'list_bills',
      'list_goals',
    ]) {
      await executor.execute(
        toolName: name,
        arguments: const {},
        context: const ToolContext(),
      );
    }
    await executor.execute(
      toolName: 'summarize_spending',
      arguments: const {'month': '2026-01'},
      context: const ToolContext(),
    );
  });
}
