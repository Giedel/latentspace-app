import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_errors.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<String> createCategory({String name = 'Groceries'}) async {
    final category = await service.createCategory(name: name, kind: 'expense');
    return category.id;
  }

  group('createBudget', () {
    test('creates one active budget for a category', () async {
      final categoryId = await createCategory();

      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 50000,
        currency: 'USD',
      );

      expect(budget.categoryId, categoryId);
      expect(budget.amountMinor, 50000);
      expect(budget.currency, 'USD');
      expect(budget.deletedAt, isNull);
    });

    test('allows a zero limit', () async {
      final categoryId = await createCategory();

      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 0,
        currency: 'USD',
      );

      expect(budget.amountMinor, 0);
    });

    test('rejects a negative limit', () async {
      final categoryId = await createCategory();

      await expectLater(
        service.createBudget(
          categoryId: categoryId,
          amountMinor: -1,
          currency: 'USD',
        ),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
    });

    test('rejects malformed currencies', () async {
      final categoryId = await createCategory();

      await expectLater(
        service.createBudget(
          categoryId: categoryId,
          amountMinor: 1,
          currency: 'usd',
        ),
        throwsFinance(FinanceErrorCode.invalidCurrency),
      );
    });

    test('rejects a missing or deleted category', () async {
      await expectLater(
        service.createBudget(
          categoryId: 'missing',
          amountMinor: 1,
          currency: 'USD',
        ),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );

      final categoryId = await createCategory();
      await service.deleteCategory(categoryId);
      await expectLater(
        service.createBudget(
          categoryId: categoryId,
          amountMinor: 1,
          currency: 'USD',
        ),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );
    });

    test('rejects a second active budget for the same category', () async {
      final categoryId = await createCategory();
      await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );

      await expectLater(
        service.createBudget(
          categoryId: categoryId,
          amountMinor: 200,
          currency: 'USD',
        ),
        throwsFinance(FinanceErrorCode.budgetAlreadyExists),
      );
    });
  });

  group('updateBudget', () {
    test('changes the limit and currency', () async {
      final categoryId = await createCategory();
      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );
      now = base.add(const Duration(days: 1));

      final updated = await service.updateBudget(
        budget.id,
        amountMinor: 250,
        currency: 'EUR',
      );

      expect(updated.amountMinor, 250);
      expect(updated.currency, 'EUR');
      expect(updated.updatedAt, now);
    });

    test('rejects invalid values', () async {
      final categoryId = await createCategory();
      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );

      await expectLater(
        service.updateBudget(budget.id, amountMinor: -1),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
      await expectLater(
        service.updateBudget(budget.id, currency: 'US'),
        throwsFinance(FinanceErrorCode.invalidCurrency),
      );
    });

    test('rejects a missing or deleted budget', () async {
      await expectLater(
        service.updateBudget('missing', amountMinor: 1),
        throwsFinance(FinanceErrorCode.budgetNotFound),
      );

      final categoryId = await createCategory();
      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );
      await service.deleteBudget(budget.id);
      await expectLater(
        service.updateBudget(budget.id, amountMinor: 1),
        throwsFinance(FinanceErrorCode.budgetNotFound),
      );
    });
  });

  group('soft delete and restore', () {
    test('deleting frees the category for a new budget', () async {
      final categoryId = await createCategory();
      final first = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );

      await service.deleteBudget(first.id);
      final second = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 200,
        currency: 'USD',
      );

      expect(second.id, isNot(first.id));
      expect(await service.listActiveBudgets(), hasLength(1));
    });

    test('restoring a conflicting budget is a typed error', () async {
      final categoryId = await createCategory();
      final first = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );
      await service.deleteBudget(first.id);
      final second = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 200,
        currency: 'USD',
      );

      await expectLater(
        service.restoreBudget(first.id),
        throwsFinance(FinanceErrorCode.budgetAlreadyExists),
      );

      final row = await database.financeBudgetDao.findById(first.id);
      expect(row!.deletedAt, isNotNull);
      expect((await service.listActiveBudgets()).single.id, second.id);
    });

    test('restoring without a conflict works', () async {
      final categoryId = await createCategory();
      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );
      await service.deleteBudget(budget.id);

      await service.restoreBudget(budget.id);

      expect((await service.listActiveBudgets()).single.id, budget.id);
    });

    test('delete rejects a missing or already deleted budget', () async {
      await expectLater(
        service.deleteBudget('missing'),
        throwsFinance(FinanceErrorCode.budgetNotFound),
      );

      final categoryId = await createCategory();
      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );
      await service.deleteBudget(budget.id);
      await expectLater(
        service.deleteBudget(budget.id),
        throwsFinance(FinanceErrorCode.budgetNotFound),
      );
    });

    test('restore rejects a missing or active budget', () async {
      await expectLater(
        service.restoreBudget('missing'),
        throwsFinance(FinanceErrorCode.budgetNotFound),
      );

      final categoryId = await createCategory();
      final budget = await service.createBudget(
        categoryId: categoryId,
        amountMinor: 100,
        currency: 'USD',
      );
      await expectLater(
        service.restoreBudget(budget.id),
        throwsFinance(FinanceErrorCode.budgetNotFound),
      );
    });
  });

  group('budget reads', () {
    test('listActiveBudgets validates the limit', () async {
      await expectLater(
        service.listActiveBudgets(limit: 0),
        throwsFinance(FinanceErrorCode.invalidLimit),
      );
      await expectLater(
        service.listActiveBudgets(limit: FinanceService.maxLimit + 1),
        throwsFinance(FinanceErrorCode.invalidLimit),
      );
    });

    test('listBudgetProgressForMonth reports the month progress', () async {
      final categoryId = await createCategory();
      await service.createBudget(
        categoryId: categoryId,
        amountMinor: 1000,
        currency: 'USD',
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 400,
        currency: 'USD',
        categoryId: categoryId,
        occurredAt: DateTime.utc(2026, 1, 20),
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 900,
        currency: 'USD',
        categoryId: categoryId,
        occurredAt: DateTime.utc(2026, 2, 1),
      );

      final january = await service.listBudgetProgressForMonth(
        DateTime.utc(2026, 1),
      );
      final february = await service.listBudgetProgressForMonth(
        DateTime.utc(2026, 2),
      );

      expect(january.single.spentMinor, 400);
      expect(january.single.remainingMinor, 600);
      expect(january.single.percent, 40);
      expect(january.single.isOverBudget, isFalse);
      expect(february.single.spentMinor, 900);
      expect(february.single.percent, 90);
    });
  });
}
