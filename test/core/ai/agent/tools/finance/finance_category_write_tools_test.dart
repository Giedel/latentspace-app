import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/tools/agent_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/create_category_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/delete_category_tool.dart';
import 'package:latentspace/core/ai/agent/tools/finance/update_category_tool.dart';
import 'package:latentspace/core/ai/agent/tools/tool_exceptions.dart';

import 'finance_tool_test_context.dart';

void main() {
  setUp(setUpFinanceTools);
  tearDown(tearDownFinanceTools);

  group('create_category', () {
    test('creates a category and returns a compact summary', () async {
      final result = await CreateCategoryTool(service).execute(
        const ToolContext(),
        {'name': '  Groceries  ', 'kind': 'expense'},
      );
      final output = result.toJson();

      expect(output['created'], isTrue);
      expect(output['name'], 'Groceries');
      expect(output['kind'], 'expense');
      expect(output['untrusted_content_notice'], isNotEmpty);

      final stored = await database.financeCategoryDao.findById(
        output['id']! as String,
      );
      expect(stored!.name, 'Groceries');
    });

    test('rejects a blank name without writing', () async {
      await expectLater(
        CreateCategoryTool(service)
            .execute(const ToolContext(), {'name': '   ', 'kind': 'expense'}),
        throwsA(isA<ToolValidationException>()),
      );
      expect(await database.financeCategoryDao.getActiveCategories(), isEmpty);
    });

    test('rejects an unknown kind', () async {
      await expectLater(
        CreateCategoryTool(service).execute(const ToolContext(), {
          'name': 'Groceries',
          'kind': 'transfer',
        }),
        throwsA(isA<ToolValidationException>()),
      );
    });
  });

  group('update_category', () {
    test('renames the category', () async {
      final category = await service.createCategory(
        name: 'Old',
        kind: 'expense',
      );

      final result = await UpdateCategoryTool(service)
          .execute(const ToolContext(), {'id': category.id, 'name': '  New  '});

      expect(result.toJson()['updated'], isTrue);
      expect(result.toJson()['name'], 'New');
      final stored = await database.financeCategoryDao.findById(category.id);
      expect(stored!.name, 'New');
    });

    test('rejects a missing category', () async {
      await expectLater(
        UpdateCategoryTool(service)
            .execute(const ToolContext(), {'id': 'missing', 'name': 'New'}),
        throwsA(
          isA<ToolExecutionException>().having(
            (error) => error.message,
            'message',
            'The finance record was not found',
          ),
        ),
      );
    });
  });

  group('delete_category', () {
    test('soft-deletes the category and keeps its transactions', () async {
      final category = await service.createCategory(
        name: 'Food',
        kind: 'expense',
      );
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 500,
        currency: 'USD',
        categoryId: category.id,
        occurredAt: DateTime.utc(2026, 1, 5),
      );

      final result = await DeleteCategoryTool(service)
          .execute(const ToolContext(), {'id': category.id});

      expect(result.toJson()['deleted'], isTrue);
      final stored = await database.financeCategoryDao.findById(category.id);
      expect(stored, isNotNull);
      expect(stored!.deletedAt, isNotNull);
      expect(
        await database.financeTransactionDao.findById(transaction.id),
        isNotNull,
      );
      expect(await database.financeCategoryDao.getActiveCategories(), isEmpty);
    });

    test('rejects a missing category', () async {
      await expectLater(
        DeleteCategoryTool(service)
            .execute(const ToolContext(), {'id': 'missing'}),
        throwsA(isA<ToolExecutionException>()),
      );
    });
  });
}
