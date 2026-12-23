import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/create_budget_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/delete_budget_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/update_budget_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';
import 'package:latentspace/core/database/app_database.dart';

import 'finance_tool_test_context.dart';

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  late FinanceCategory category;

  setUp(() async {
    category = await service.createCategory(name: 'Food', kind: 'expense');
  });

  group('create_budget', () {
    test('creates a budget and returns a compact summary', () async {
      final result = await CreateBudgetTool(service).execute(
        const ToolContext(),
        {'category_id': category.id, 'amount_minor': 5000, 'currency': 'USD'},
      );
      final output = result.toJson();

      expect(output['created'], isTrue);
      expect(output['category_id'], category.id);
      expect(output['amount_minor'], 5000);
      expect(output['currency'], 'USD');
      expect(output['untrusted_content_notice'], isNotEmpty);

      final stored = await database.financeBudgetDao.findById(
        output['id']! as String,
      );
      expect(stored!.amountMinor, 5000);
    });

    test('rejects a second active budget for the same category', () async {
      await service.createBudget(
        categoryId: category.id,
        amountMinor: 5000,
        currency: 'USD',
      );

      await expectLater(
        CreateBudgetTool(service).execute(const ToolContext(), {
          'category_id': category.id,
          'amount_minor': 100,
          'currency': 'USD',
        }),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            'A budget already exists for this category',
          ),
        ),
      );
      expect(await database.financeBudgetDao.getActiveBudgets(), hasLength(1));
    });

    test('rejects a missing category', () async {
      await expectLater(
        CreateBudgetTool(service).execute(const ToolContext(), {
          'category_id': 'missing',
          'amount_minor': 100,
          'currency': 'USD',
        }),
        throwsA(isA<ToolExecutionException>()),
      );
    });

    test('rejects a negative limit', () async {
      await expectLater(
        CreateBudgetTool(service).execute(const ToolContext(), {
          'category_id': category.id,
          'amount_minor': -1,
          'currency': 'USD',
        }),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.financeBudgetDao.getActiveBudgets(), isEmpty);
    });
  });

  group('update_budget', () {
    test('updates the limit', () async {
      final budget = await service.createBudget(
        categoryId: category.id,
        amountMinor: 5000,
        currency: 'USD',
      );

      final result = await UpdateBudgetTool(
        service,
      ).execute(const ToolContext(), {'id': budget.id, 'amount_minor': 7500});

      expect(result.toJson()['updated'], isTrue);
      final stored = await database.financeBudgetDao.findById(budget.id);
      expect(stored!.amountMinor, 7500);
    });

    test('rejects an update with no fields', () async {
      final budget = await service.createBudget(
        categoryId: category.id,
        amountMinor: 5000,
        currency: 'USD',
      );

      await expectLater(
        UpdateBudgetTool(service)
            .execute(const ToolContext(), {'id': budget.id}),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('delete_budget', () {
    test('soft-deletes the budget and frees the category', () async {
      final budget = await service.createBudget(
        categoryId: category.id,
        amountMinor: 5000,
        currency: 'USD',
      );

      final result = await DeleteBudgetTool(service)
          .execute(const ToolContext(), {'id': budget.id});

      expect(result.toJson()['deleted'], isTrue);
      final stored = await database.financeBudgetDao.findById(budget.id);
      expect(stored!.deletedAt, isNotNull);

      final replacement = await service.createBudget(
        categoryId: category.id,
        amountMinor: 1000,
        currency: 'USD',
      );
      expect(replacement.categoryId, category.id);
    });
  });
}
