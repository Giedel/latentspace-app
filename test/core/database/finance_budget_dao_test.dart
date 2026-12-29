import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/daos/finance_budget_dao.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late FinanceBudgetDao dao;

  final base = DateTime.utc(2026, 1, 1, 9);

  setUp(() async {
    database = createTestDatabase();
    dao = database.financeBudgetDao;
    await database.customStatement('DELETE FROM finance_budgets');
    await database.customStatement('DELETE FROM finance_categories');
    for (var index = 1; index <= 5; index++) {
      await database.financeCategoryDao.insertCategory(
        FinanceCategoriesCompanion.insert(
          id: 'cat-$index',
          name: 'Category $index',
          kind: 'expense',
          createdAt: base,
          updatedAt: base,
        ),
      );
    }
  });

  tearDown(() async {
    await database.close();
  });

  Future<FinanceBudget> insertBudget({
    String id = 'budget-1',
    String categoryId = 'cat-1',
    int amountMinor = 50000,
    String currency = 'USD',
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) async {
    final created = createdAt ?? base;
    final updated = updatedAt ?? created;
    await dao.insertBudget(
      FinanceBudgetsCompanion.insert(
        id: id,
        categoryId: categoryId,
        amountMinor: amountMinor,
        currency: currency,
        createdAt: created,
        updatedAt: updated,
        deletedAt: deletedAt == null ? const Value.absent() : Value(deletedAt),
      ),
    );
    return (await dao.findById(id))!;
  }

  group('create and read', () {
    test('creates and reads a budget', () async {
      final budget = await insertBudget(amountMinor: 12345, currency: 'EUR');

      expect(budget.id, 'budget-1');
      expect(budget.categoryId, 'cat-1');
      expect(budget.amountMinor, 12345);
      expect(budget.currency, 'EUR');
      expect(budget.createdAt.isAtSameMomentAs(base), isTrue);
      expect(budget.deletedAt, isNull);
    });

    test('find returns null for an unknown id', () async {
      expect(await dao.findById('missing'), isNull);
    });

    test('find returns a soft-deleted budget', () async {
      await insertBudget(deletedAt: base.add(const Duration(days: 1)));

      expect(await dao.findById('budget-1'), isNotNull);
    });
  });

  group('one active budget per category', () {
    test('a second active budget for the same category throws', () async {
      await insertBudget(id: 'budget-1', categoryId: 'cat-1');

      expect(
        () => insertBudget(id: 'budget-2', categoryId: 'cat-1'),
        throwsA(isA<SqliteException>()),
      );
    });

    test('a deleted budget frees the category for a new active one', () async {
      await insertBudget(id: 'budget-1', categoryId: 'cat-1');
      await dao.softDeleteBudget(
        'budget-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      await insertBudget(id: 'budget-2', categoryId: 'cat-1');

      final active = await dao.findActiveBudgetForCategory('cat-1');
      expect(active!.id, 'budget-2');
    });

    test(
      'restoring a budget throws when the category already has one',
      () async {
        await insertBudget(id: 'budget-1', categoryId: 'cat-1');
        await dao.softDeleteBudget(
          'budget-1',
          deletedAt: base.add(const Duration(days: 1)),
        );
        await insertBudget(id: 'budget-2', categoryId: 'cat-1');

        expect(
          () => dao.restoreBudget(
            'budget-1',
            updatedAt: base.add(const Duration(days: 2)),
          ),
          throwsA(isA<SqliteException>()),
        );
      },
    );

    test('findActiveBudgetForCategory ignores deleted budgets', () async {
      await insertBudget(
        id: 'budget-1',
        categoryId: 'cat-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(await dao.findActiveBudgetForCategory('cat-1'), isNull);
    });
  });

  group('listing', () {
    test('lists active budgets only, newest first then by id', () async {
      final newer = base.add(const Duration(days: 1));
      await insertBudget(id: 'b', categoryId: 'cat-1', createdAt: newer);
      await insertBudget(id: 'a', categoryId: 'cat-2', createdAt: newer);
      await insertBudget(id: 'c', categoryId: 'cat-3', createdAt: base);
      await insertBudget(
        id: 'deleted',
        categoryId: 'cat-4',
        createdAt: newer,
        deletedAt: newer,
      );

      final budgets = await dao.getActiveBudgets();

      expect(budgets.map((budget) => budget.id), ['a', 'b', 'c']);
    });

    test('respects a list limit and offset', () async {
      await insertBudget(
        id: 'a',
        categoryId: 'cat-1',
        createdAt: DateTime.utc(2026, 1, 1),
      );
      await insertBudget(
        id: 'b',
        categoryId: 'cat-2',
        createdAt: DateTime.utc(2026, 1, 2),
      );
      await insertBudget(
        id: 'c',
        categoryId: 'cat-3',
        createdAt: DateTime.utc(2026, 1, 3),
      );

      expect(
        (await dao.getActiveBudgets(limit: 2)).map((budget) => budget.id),
        ['c', 'b'],
      );
      expect(
        (await dao.getActiveBudgets(
          limit: 2,
          offset: 2,
        )).map((budget) => budget.id),
        ['a'],
      );
    });
  });

  group('soft delete and restore', () {
    test('soft delete keeps the row and records both timestamps', () async {
      await insertBudget();
      final deletedAt = base.add(const Duration(days: 2));

      final rows = await dao.softDeleteBudget('budget-1', deletedAt: deletedAt);

      expect(rows, 1);
      final budget = await dao.findById('budget-1');
      expect(budget, isNotNull);
      expect(budget!.deletedAt!.isAtSameMomentAs(deletedAt), isTrue);
      expect(budget.updatedAt.isAtSameMomentAs(deletedAt), isTrue);
      expect(await dao.getActiveBudgets(), isEmpty);
    });

    test('soft deleting an already-deleted budget changes nothing', () async {
      final originalDeletedAt = base;
      await insertBudget(deletedAt: originalDeletedAt);

      final rows = await dao.softDeleteBudget(
        'budget-1',
        deletedAt: base.add(const Duration(days: 1)),
      );

      expect(rows, 0);
      final budget = await dao.findById('budget-1');
      expect(budget!.deletedAt!.isAtSameMomentAs(originalDeletedAt), isTrue);
    });

    test('restores a deleted budget and updates updated_at', () async {
      await insertBudget(deletedAt: base.add(const Duration(days: 1)));
      final restoredAt = base.add(const Duration(days: 2));

      final rows = await dao.restoreBudget('budget-1', updatedAt: restoredAt);

      expect(rows, 1);
      final budget = await dao.findById('budget-1');
      expect(budget!.deletedAt, isNull);
      expect(budget.updatedAt.isAtSameMomentAs(restoredAt), isTrue);
      expect((await dao.getActiveBudgets()).map((budget) => budget.id), [
        'budget-1',
      ]);
    });

    test('restoring an active budget changes nothing', () async {
      await insertBudget();

      final rows = await dao.restoreBudget(
        'budget-1',
        updatedAt: base.add(const Duration(days: 3)),
      );

      expect(rows, 0);
    });
  });

  test('lists deleted budgets by most recent deletion', () async {
    await insertBudget(id: 'active');
    await insertBudget(
      id: 'early',
      deletedAt: base.add(const Duration(days: 1)),
    );
    await insertBudget(
      id: 'late',
      deletedAt: base.add(const Duration(days: 3)),
    );
    await insertBudget(
      id: 'middle',
      deletedAt: base.add(const Duration(days: 2)),
    );

    final deleted = await dao.getDeletedBudgets();

    expect(deleted.map((row) => row.id), ['late', 'middle', 'early']);
    expect((await dao.getDeletedBudgets(limit: 1)).single.id, 'late');
  });
}
