import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_errors.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  group('createCategory', () {
    test('trims the name and stores the kind', () async {
      final category = await service.createCategory(
        name: '  Groceries  ',
        kind: 'expense',
      );

      expect(category.name, 'Groceries');
      expect(category.kind, 'expense');
      expect(category.deletedAt, isNull);
      expect(category.createdAt, base);
      expect(
        await database.financeCategoryDao.findById(category.id),
        isNotNull,
      );
    });

    test('accepts income categories', () async {
      final category = await service.createCategory(
        name: 'Salary',
        kind: 'income',
      );

      expect(category.kind, 'income');
    });

    test('accepts a name of exactly 100 characters', () async {
      final category = await service.createCategory(
        name: 'a' * 100,
        kind: 'expense',
      );

      expect(category.name, hasLength(100));
    });

    test('rejects empty and whitespace-only names', () async {
      await expectLater(
        service.createCategory(name: '', kind: 'expense'),
        throwsFinance(FinanceErrorCode.invalidCategoryName),
      );
      await expectLater(
        service.createCategory(name: '   ', kind: 'expense'),
        throwsFinance(FinanceErrorCode.invalidCategoryName),
      );
    });

    test('rejects names longer than 100 characters', () async {
      await expectLater(
        service.createCategory(name: 'a' * 101, kind: 'expense'),
        throwsFinance(FinanceErrorCode.invalidCategoryName),
      );
    });

    test('rejects unknown kinds', () async {
      await expectLater(
        service.createCategory(name: 'Transfer', kind: 'transfer'),
        throwsFinance(FinanceErrorCode.invalidCategoryKind),
      );
    });
  });

  group('renameCategory', () {
    test('trims and stores the new name', () async {
      final category = await service.createCategory(
        name: 'Old',
        kind: 'expense',
      );
      now = base.add(const Duration(days: 1));

      final renamed = await service.renameCategory(category.id, '  New  ');

      expect(renamed.name, 'New');
      expect(renamed.updatedAt, now);
    });

    test('rejects an invalid name', () async {
      final category = await service.createCategory(
        name: 'Old',
        kind: 'expense',
      );

      await expectLater(
        service.renameCategory(category.id, ''),
        throwsFinance(FinanceErrorCode.invalidCategoryName),
      );
    });

    test('rejects a missing or deleted category', () async {
      await expectLater(
        service.renameCategory('missing', 'New'),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );

      final category = await service.createCategory(
        name: 'Old',
        kind: 'expense',
      );
      await service.deleteCategory(category.id);
      await expectLater(
        service.renameCategory(category.id, 'New'),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );
    });
  });

  group('soft delete and restore', () {
    test('delete hides the category but keeps the row', () async {
      final category = await service.createCategory(
        name: 'Groceries',
        kind: 'expense',
      );

      await service.deleteCategory(category.id);

      expect(await service.listActiveCategories(), isEmpty);
      final row = await database.financeCategoryDao.findById(category.id);
      expect(row, isNotNull);
      expect(row!.deletedAt, isNotNull);
    });

    test('restore brings the category back', () async {
      final category = await service.createCategory(
        name: 'Groceries',
        kind: 'expense',
      );
      await service.deleteCategory(category.id);

      await service.restoreCategory(category.id);

      final active = await service.listActiveCategories();
      expect(active.single.id, category.id);
      expect(active.single.deletedAt, isNull);
    });

    test('delete rejects a missing or already deleted category', () async {
      await expectLater(
        service.deleteCategory('missing'),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );

      final category = await service.createCategory(
        name: 'Groceries',
        kind: 'expense',
      );
      await service.deleteCategory(category.id);
      await expectLater(
        service.deleteCategory(category.id),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );
    });

    test('restore rejects a missing or active category', () async {
      await expectLater(
        service.restoreCategory('missing'),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );

      final category = await service.createCategory(
        name: 'Groceries',
        kind: 'expense',
      );
      await expectLater(
        service.restoreCategory(category.id),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );
    });
  });

  group('listActiveCategories', () {
    test('returns only active categories in name order', () async {
      final b = await service.createCategory(name: 'Beta', kind: 'expense');
      await service.createCategory(name: 'Alpha', kind: 'expense');
      await service.deleteCategory(b.id);

      final active = await service.listActiveCategories();

      expect(active.map((category) => category.name), ['Alpha']);
    });

    test('validates the limit', () async {
      await expectLater(
        service.listActiveCategories(limit: 0),
        throwsFinance(FinanceErrorCode.invalidLimit),
      );
      await expectLater(
        service.listActiveCategories(limit: FinanceService.maxLimit + 1),
        throwsFinance(FinanceErrorCode.invalidLimit),
      );
    });
  });

  group('name uniqueness', () {
    test('rejects a duplicate name regardless of case and spacing', () async {
      await service.createCategory(name: 'Food', kind: 'expense');

      await expectLater(
        service.createCategory(name: '  food ', kind: 'expense'),
        throwsFinance(FinanceErrorCode.invalidCategoryName),
      );
    });

    test('allows the same name again after a soft delete', () async {
      final first = await service.createCategory(name: 'Food', kind: 'expense');
      await service.deleteCategory(first.id);

      final second = await service.createCategory(name: 'Food', kind: 'income');

      expect(second.name, 'Food');
    });

    test(
      'rename rejects another category\'s name but allows its own',
      () async {
        final first = await service.createCategory(
          name: 'Food',
          kind: 'expense',
        );
        await service.createCategory(name: 'Rent', kind: 'expense');

        await expectLater(
          service.renameCategory(first.id, 'rent'),
          throwsFinance(FinanceErrorCode.invalidCategoryName),
        );
        final renamed = await service.renameCategory(first.id, 'Food');
        expect(renamed.name, 'Food');
      },
    );
  });

  group('deleteCategory', () {
    test('soft-deletes the category\'s active budget with it', () async {
      final category = await service.createCategory(
        name: 'Food',
        kind: 'expense',
      );
      final budget = await service.createBudget(
        categoryId: category.id,
        amountMinor: 5000,
        currency: 'USD',
      );

      await service.deleteCategory(category.id);

      final stored = await database.financeBudgetDao.findById(budget.id);
      expect(stored, isNotNull);
      expect(stored!.deletedAt, isNotNull);
      expect(await service.listActiveBudgets(), isEmpty);
    });
  });
}
