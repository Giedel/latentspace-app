import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/list_budgets_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/list_finance_categories_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/list_transactions_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/summarize_spending_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

import 'finance_tool_test_context.dart';

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  group('list_finance_categories', () {
    test('lists active categories in name order', () async {
      final groceries = await service.createCategory(
        name: 'Groceries',
        kind: 'expense',
      );
      await service.createCategory(name: 'Salary', kind: 'income');
      final removed = await service.createCategory(
        name: 'Removed',
        kind: 'expense',
      );
      await service.deleteCategory(removed.id);

      final result = await ListFinanceCategoriesTool(service)
          .execute(const ToolContext(), const {});
      final output = result.toJson();
      final categories = output['categories'] as List;

      expect(categories.map((category) => (category as Map)['name']), [
        'Groceries',
        'Salary',
      ]);
      expect(categories.first, containsPair('id', groceries.id));
      expect(categories.first, containsPair('kind', 'expense'));
      expect(output['count'], 2);
      expect(output['untrusted_content_notice'], isNotEmpty);
    });

    test('applies the default limit', () async {
      for (var i = 0; i < 12; i++) {
        await service.createCategory(
          name: 'Category ${i.toString().padLeft(2, '0')}',
          kind: 'expense',
        );
      }

      final result = await ListFinanceCategoriesTool(service)
          .execute(const ToolContext(), const {});

      expect(result.toJson()['categories'] as List, hasLength(10));
    });
  });

  group('list_transactions', () {
    test('lists newest active transactions with bounded notes', () async {
      final food = await service.createCategory(name: 'Food', kind: 'expense');
      final older = await service.createTransaction(
        kind: 'expense',
        amountMinor: 500,
        currency: 'USD',
        categoryId: food.id,
        note: 'Older',
        occurredAt: DateTime.utc(2026, 1, 5),
      );
      final newer = await service.createTransaction(
        kind: 'income',
        amountMinor: 200000,
        currency: 'USD',
        note: 'x' * 400,
        occurredAt: DateTime.utc(2026, 1, 10),
      );
      final removed = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 12),
      );
      await service.deleteTransaction(removed.id);

      final result = await ListTransactionsTool(service)
          .execute(const ToolContext(), const {});
      final transactions = result.toJson()['transactions'] as List;

      expect(transactions.map((transaction) => (transaction as Map)['id']), [
        newer.id,
        older.id,
      ]);
      final first = transactions.first as Map;
      expect(first['kind'], 'income');
      expect(first['amount_minor'], 200000);
      expect(first['currency'], 'USD');
      expect(first['occurred_on'], '2026-01-10');
      expect(first['note_truncated'], isTrue);
      expect(first['note'] as String, hasLength(160));
      expect(transactions.last, containsPair('category_id', food.id));
    });

    test('filters by date range, both days included', () async {
      final firstDay = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 1),
      );
      final lastDay = await service.createTransaction(
        kind: 'expense',
        amountMinor: 200,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 31),
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 300,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 2, 1),
      );

      final result = await ListTransactionsTool(service).execute(
        const ToolContext(),
        const {'from': '2026-01-01', 'to': '2026-01-31'},
      );
      final transactions = result.toJson()['transactions'] as List;

      expect(transactions.map((transaction) => (transaction as Map)['id']), [
        lastDay.id,
        firstDay.id,
      ]);

      final narrowed = await ListTransactionsTool(service).execute(
        const ToolContext(),
        const {'from': '2026-01-31', 'to': '2026-01-31'},
      );
      expect(
        (narrowed.toJson()['transactions'] as List).map(
          (transaction) => (transaction as Map)['id'],
        ),
        [lastDay.id],
      );
    });

    test('rejects an unparseable date', () async {
      await expectLater(
        ListTransactionsTool(service).execute(const ToolContext(), const {
          'from': 'not-a-date',
          'to': '2026-02-01',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });

    test('one bound alone leaves the other side open', () async {
      for (final day in [1, 15, 31]) {
        await service.createTransaction(
          kind: 'expense',
          amountMinor: day,
          currency: 'USD',
          occurredAt: DateTime.utc(2026, 1, day),
        );
      }
      Future<List<Object?>> amounts(Map<String, Object?> range) async => [
        for (final row
            in (await ListTransactionsTool(
                  service,
                ).execute(const ToolContext(), range)).toJson()['transactions']
                as List)
          (row as Map)['amount_minor'],
      ];
      expect(await amounts(const {'from': '2026-01-15'}), [31, 15]);
      expect(await amounts(const {'to': '2026-01-15'}), [15, 1]);
      expect(await amounts(const {'from': '2026-01', 'to': '2026-01'}), [
        31,
        15,
        1,
      ]);
    });

    test('maps an empty range to a validation error', () async {
      await expectLater(
        ListTransactionsTool(service).execute(const ToolContext(), const {
          'from': '2026-02-01',
          'to': '2026-01-01',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('summarize_spending', () {
    test('summarizes a month with totals, budgets and flags', () async {
      final food = await service.createCategory(name: 'Food', kind: 'expense');
      final salary = await service.createCategory(
        name: 'Salary',
        kind: 'income',
      );
      await service.createBudget(
        categoryId: food.id,
        amountMinor: 5000,
        currency: 'USD',
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 1200,
        currency: 'USD',
        categoryId: food.id,
        occurredAt: DateTime.utc(2026, 1, 10),
      );
      await service.createTransaction(
        kind: 'income',
        amountMinor: 100000,
        currency: 'USD',
        categoryId: salary.id,
        occurredAt: DateTime.utc(2026, 1, 5),
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 300,
        currency: 'EUR',
        occurredAt: DateTime.utc(2026, 1, 20),
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 999,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 2, 1),
      );

      final result = await SummarizeSpendingTool(service)
          .execute(const ToolContext(), const {'month': '2026-01'});
      final output = result.toJson();

      expect(output['month'], '2026-01');
      final usd = (output['currency_totals'] as List).cast<Map>().singleWhere(
        (total) => total['currency'] == 'USD',
      );
      expect(usd['income_minor'], 100000);
      expect(usd['expense_minor'], 1200);
      expect(usd['net_minor'], 98800);
      expect(output['has_uncategorized_spending'], isTrue);
      expect(output['has_multiple_currencies'], isTrue);

      final budget = (output['budgets'] as List).single as Map;
      expect(budget['category_name'], 'Food');
      expect(budget['spent_minor'], 1200);
      expect(budget['remaining_minor'], 3800);
      expect(budget['percent'], 24);
      expect(budget['over_budget'], isFalse);
      expect(output['untrusted_content_notice'], isNotEmpty);
    });

    test('bounds long category and budget lists', () async {
      for (var i = 0; i < 25; i++) {
        final category = await service.createCategory(
          name: 'C${i.toString().padLeft(2, '0')}',
          kind: 'expense',
        );
        await service.createTransaction(
          kind: 'expense',
          amountMinor: 100,
          currency: 'USD',
          categoryId: category.id,
          occurredAt: DateTime.utc(2026, 1, 10),
        );
        await service.createBudget(
          categoryId: category.id,
          amountMinor: 1000,
          currency: 'USD',
        );
      }

      final result = await SummarizeSpendingTool(service)
          .execute(const ToolContext(), const {'month': '2026-01-15'});
      final output = result.toJson();

      expect(output['category_totals'] as List, hasLength(20));
      expect(output['category_totals_truncated'], 5);
      expect(output['budgets'] as List, hasLength(20));
      expect(output['budgets_truncated'], 5);
    });

    test('rejects a missing or unparseable month', () async {
      await expectLater(
        SummarizeSpendingTool(service).execute(const ToolContext(), const {}),
        throwsA(isA<ToolValidationException>()),
      );
      await expectLater(
        SummarizeSpendingTool(service)
            .execute(const ToolContext(), const {'month': 'yesterday'}),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('list_budgets', () {
    test('lists active budgets and excludes deleted ones', () async {
      final food = await service.createCategory(name: 'Food', kind: 'expense');
      final rent = await service.createCategory(name: 'Rent', kind: 'expense');
      final foodBudget = await service.createBudget(
        categoryId: food.id,
        amountMinor: 5000,
        currency: 'USD',
      );
      final rentBudget = await service.createBudget(
        categoryId: rent.id,
        amountMinor: 90000,
        currency: 'USD',
      );
      await service.deleteBudget(rentBudget.id);

      final result = await ListBudgetsTool(service)
          .execute(const ToolContext(), const {});
      final budgets = result.toJson()['budgets'] as List;

      expect(budgets, hasLength(1));
      final budget = budgets.single as Map;
      expect(budget['id'], foodBudget.id);
      expect(budget['category_id'], food.id);
      expect(budget['amount_minor'], 5000);
      expect(budget['currency'], 'USD');
    });
  });
}
