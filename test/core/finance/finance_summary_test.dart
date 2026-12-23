import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_summary.dart';

void main() {
  final createdAt = DateTime.utc(2026, 1, 1);

  FinanceTransaction transaction({
    required String id,
    String kind = 'expense',
    int amountMinor = 100,
    String currency = 'USD',
    String? categoryId,
    DateTime? occurredAt,
    DateTime? deletedAt,
  }) {
    return FinanceTransaction(
      id: id,
      kind: kind,
      amountMinor: amountMinor,
      currency: currency,
      categoryId: categoryId,
      note: '',
      occurredAt: occurredAt ?? DateTime.utc(2028, 2, 10),
      createdAt: createdAt,
      updatedAt: createdAt,
      deletedAt: deletedAt,
    );
  }

  FinanceCategory category({
    required String id,
    String name = 'Groceries',
    String kind = 'expense',
    DateTime? deletedAt,
  }) {
    return FinanceCategory(
      id: id,
      name: name,
      kind: kind,
      createdAt: createdAt,
      updatedAt: createdAt,
      deletedAt: deletedAt,
    );
  }

  FinanceBudget budget({
    required String id,
    required String categoryId,
    int amountMinor = 10000,
    String currency = 'USD',
    DateTime? deletedAt,
  }) {
    return FinanceBudget(
      id: id,
      categoryId: categoryId,
      amountMinor: amountMinor,
      currency: currency,
      createdAt: createdAt,
      updatedAt: createdAt,
      deletedAt: deletedAt,
    );
  }

  final february = (
    from: DateTime.utc(2028, 2, 1),
    to: DateTime.utc(2028, 3, 1),
  );

  FinanceSummary summary({
    required List<FinanceTransaction> transactions,
    List<FinanceCategory> categories = const [],
    List<FinanceBudget> budgets = const [],
    DateTime? from,
    DateTime? to,
  }) {
    return FinanceSummary.calculate(
      from: from ?? february.from,
      to: to ?? february.to,
      transactions: transactions,
      categories: categories,
      budgets: budgets,
    );
  }

  group('monthly totals', () {
    test('groups income, expense and net per currency', () {
      final result = summary(
        transactions: [
          transaction(id: '1', kind: 'income', amountMinor: 500000),
          transaction(id: '2', amountMinor: 12345),
          transaction(id: '3', amountMinor: 6789),
          transaction(id: '4', amountMinor: 1000, currency: 'EUR'),
          transaction(
            id: '5',
            kind: 'income',
            amountMinor: 2000,
            currency: 'EUR',
          ),
        ],
      );

      expect(result.currencyTotals, hasLength(2));
      final usd = result.totalsFor('USD')!;
      expect(usd.incomeMinor, 500000);
      expect(usd.expenseMinor, 19134);
      expect(usd.netMinor, 480866);
      final eur = result.totalsFor('EUR')!;
      expect(eur.incomeMinor, 2000);
      expect(eur.expenseMinor, 1000);
      expect(eur.netMinor, 1000);
    });

    test('never converts or merges currencies', () {
      final result = summary(
        transactions: [
          transaction(id: '1', amountMinor: 100, currency: 'USD'),
          transaction(id: '2', amountMinor: 200, currency: 'EUR'),
        ],
      );

      expect(result.totalsFor('USD')!.expenseMinor, 100);
      expect(result.totalsFor('EUR')!.expenseMinor, 200);
      expect(result.currencyTotals.map((t) => t.currency), ['EUR', 'USD']);
    });

    test('keeps minor units exact', () {
      final result = summary(
        transactions: [
          transaction(id: '1', amountMinor: 10),
          transaction(id: '2', amountMinor: 20),
        ],
      );

      expect(result.totalsFor('USD')!.expenseMinor, 30);
    });

    test('a month without rows has no totals', () {
      final result = summary(transactions: []);

      expect(result.currencyTotals, isEmpty);
      expect(result.categoryTotals, isEmpty);
      expect(result.hasUncategorizedSpending, isFalse);
      expect(result.hasMultipleCurrencies, isFalse);
    });
  });

  group('date handling', () {
    test('includes the leap day of February 2028', () {
      final result = summary(
        transactions: [
          transaction(
            id: 'leap',
            amountMinor: 111,
            occurredAt: DateTime.utc(2028, 2, 29),
          ),
        ],
      );

      expect(result.totalsFor('USD')!.expenseMinor, 111);
    });

    test('a half-open range includes from and excludes to', () {
      final result = summary(
        transactions: [
          transaction(
            id: 'before',
            amountMinor: 1,
            occurredAt: february.from.subtract(const Duration(days: 1)),
          ),
          transaction(id: 'first', amountMinor: 2, occurredAt: february.from),
          transaction(
            id: 'last',
            amountMinor: 4,
            occurredAt: february.to.subtract(const Duration(milliseconds: 1)),
          ),
          transaction(id: 'next', amountMinor: 8, occurredAt: february.to),
        ],
      );

      expect(result.totalsFor('USD')!.expenseMinor, 6);
    });

    test('rejects an empty or reversed range', () {
      expect(
        () => summary(transactions: [], to: february.from),
        throwsArgumentError,
      );
      expect(
        () => summary(transactions: [], from: february.to, to: february.from),
        throwsArgumentError,
      );
    });
  });

  group('per-category totals', () {
    test('splits income and expense per category and currency', () {
      final result = summary(
        categories: [
          category(id: 'cat-a', name: 'Groceries'),
          category(id: 'cat-b', name: 'Salary', kind: 'income'),
        ],
        transactions: [
          transaction(id: '1', categoryId: 'cat-a', amountMinor: 100),
          transaction(id: '2', categoryId: 'cat-a', amountMinor: 200),
          transaction(
            id: '3',
            categoryId: 'cat-a',
            kind: 'income',
            amountMinor: 50,
          ),
          transaction(
            id: '4',
            categoryId: 'cat-b',
            kind: 'income',
            amountMinor: 5000,
          ),
          transaction(id: '5', amountMinor: 25),
        ],
      );

      final groceries = result.categoryTotals.firstWhere(
        (c) => c.categoryId == 'cat-a' && c.currency == 'USD',
      );
      expect(groceries.categoryName, 'Groceries');
      expect(groceries.expenseMinor, 300);
      expect(groceries.incomeMinor, 50);
      expect(groceries.netMinor, -250);

      final salary = result.categoryTotals.firstWhere(
        (c) => c.categoryId == 'cat-b',
      );
      expect(salary.incomeMinor, 5000);
      expect(salary.expenseMinor, 0);

      final uncategorized = result.categoryTotals.firstWhere(
        (c) => c.categoryId == null,
      );
      expect(uncategorized.categoryName, isNull);
      expect(uncategorized.expenseMinor, 25);
    });

    test('orders entries by currency, name and id', () {
      final result = summary(
        categories: [
          category(id: 'b', name: 'Beta'),
          category(id: 'a', name: 'Alpha'),
        ],
        transactions: [
          transaction(id: '1', categoryId: 'b'),
          transaction(id: '2', categoryId: 'a'),
          transaction(id: '3', currency: 'EUR', categoryId: 'a'),
        ],
      );

      expect(
        result.categoryTotals.map((c) => '${c.currency}:${c.categoryName}'),
        ['EUR:Alpha', 'USD:Alpha', 'USD:Beta'],
      );
    });
  });

  group('budget progress', () {
    List<FinanceBudget> threeBudgets() => [
      budget(id: 'b-1', categoryId: 'cat-a', amountMinor: 10000),
      budget(id: 'b-2', categoryId: 'cat-b', amountMinor: 10000),
      budget(id: 'b-3', categoryId: 'cat-c', amountMinor: 10000),
    ];

    List<FinanceTransaction> threeSpendings() => [
      transaction(id: '1', categoryId: 'cat-a', amountMinor: 2500),
      transaction(id: '2', categoryId: 'cat-b', amountMinor: 10000),
      transaction(id: '3', categoryId: 'cat-c', amountMinor: 15000),
    ];

    test('reports spent, remaining, percent and over-budget', () {
      final result = summary(
        categories: [
          category(id: 'cat-a', name: 'A'),
          category(id: 'cat-b', name: 'B'),
          category(id: 'cat-c', name: 'C'),
        ],
        budgets: threeBudgets(),
        transactions: threeSpendings(),
      );

      final under = result.budgetProgress.firstWhere(
        (b) => b.budgetId == 'b-1',
      );
      expect(under.spentMinor, 2500);
      expect(under.remainingMinor, 7500);
      expect(under.percent, 25);
      expect(under.isOverBudget, isFalse);

      final exact = result.budgetProgress.firstWhere(
        (b) => b.budgetId == 'b-2',
      );
      expect(exact.spentMinor, 10000);
      expect(exact.remainingMinor, 0);
      expect(exact.percent, 100);
      expect(exact.isOverBudget, isFalse);

      final over = result.budgetProgress.firstWhere((b) => b.budgetId == 'b-3');
      expect(over.spentMinor, 15000);
      expect(over.remainingMinor, -5000);
      expect(over.percent, 150);
      expect(over.isOverBudget, isTrue);
    });

    test('a zero limit never divides by zero', () {
      final result = summary(
        categories: [category(id: 'cat-a')],
        budgets: [
          budget(id: 'b-1', categoryId: 'cat-a', amountMinor: 0),
          budget(id: 'b-2', categoryId: 'cat-b', amountMinor: 0),
        ],
        transactions: [
          transaction(id: '1', categoryId: 'cat-b', amountMinor: 500),
        ],
      );

      final empty = result.budgetProgress.firstWhere(
        (b) => b.budgetId == 'b-1',
      );
      expect(empty.spentMinor, 0);
      expect(empty.remainingMinor, 0);
      expect(empty.percent, isNull);
      expect(empty.isOverBudget, isFalse);

      final spent = result.budgetProgress.firstWhere(
        (b) => b.budgetId == 'b-2',
      );
      expect(spent.spentMinor, 500);
      expect(spent.remainingMinor, -500);
      expect(spent.percent, isNull);
      expect(spent.isOverBudget, isTrue);
    });

    test('counts only expenses in the budget category and currency', () {
      final result = summary(
        categories: [category(id: 'cat-a')],
        budgets: [budget(id: 'b-1', categoryId: 'cat-a', amountMinor: 1000)],
        transactions: [
          transaction(id: '1', categoryId: 'cat-a', amountMinor: 400),
          transaction(
            id: '2',
            categoryId: 'cat-a',
            kind: 'income',
            amountMinor: 5000,
          ),
          transaction(
            id: '3',
            categoryId: 'cat-a',
            currency: 'EUR',
            amountMinor: 700,
          ),
          transaction(id: '4', categoryId: 'cat-b', amountMinor: 300),
        ],
      );

      expect(result.budgetProgress.single.spentMinor, 400);
    });

    test('lists stored budgets even when nothing was spent', () {
      final result = summary(
        categories: [category(id: 'cat-a', name: 'A')],
        budgets: [budget(id: 'b-1', categoryId: 'cat-a', amountMinor: 5000)],
        transactions: [],
      );

      final progress = result.budgetProgress.single;
      expect(progress.categoryName, 'A');
      expect(progress.spentMinor, 0);
      expect(progress.remainingMinor, 5000);
      expect(progress.percent, 0);
      expect(progress.isOverBudget, isFalse);
    });
  });

  group('incomplete-data flags', () {
    test('flags uncategorized spending', () {
      final withExpense = summary(
        transactions: [transaction(id: '1', amountMinor: 100)],
      );
      expect(withExpense.hasUncategorizedSpending, isTrue);

      final onlyIncome = summary(
        transactions: [transaction(id: '1', kind: 'income', amountMinor: 100)],
      );
      expect(onlyIncome.hasUncategorizedSpending, isFalse);

      final categorized = summary(
        categories: [category(id: 'cat-a')],
        transactions: [transaction(id: '1', categoryId: 'cat-a')],
      );
      expect(categorized.hasUncategorizedSpending, isFalse);
    });

    test('a soft-deleted category leaves its spending uncategorized', () {
      final result = summary(
        categories: [category(id: 'cat-a', deletedAt: createdAt)],
        transactions: [transaction(id: '1', categoryId: 'cat-a')],
      );

      expect(result.hasUncategorizedSpending, isTrue);
      expect(result.categoryTotals.single.categoryName, isNull);
    });

    test('flags more than one currency', () {
      expect(
        summary(
          transactions: [transaction(id: '1', currency: 'USD')],
        ).hasMultipleCurrencies,
        isFalse,
      );
      expect(
        summary(
          transactions: [
            transaction(id: '1', currency: 'USD'),
            transaction(id: '2', currency: 'EUR'),
          ],
        ).hasMultipleCurrencies,
        isTrue,
      );
      expect(
        summary(
          transactions: [transaction(id: '1', currency: 'USD')],
          budgets: [budget(id: 'b-1', categoryId: 'cat-a', currency: 'EUR')],
        ).hasMultipleCurrencies,
        isTrue,
      );
    });
  });

  group('soft-deleted rows', () {
    test('deleted transactions and budgets do not count', () {
      final result = summary(
        categories: [category(id: 'cat-a')],
        budgets: [budget(id: 'b-1', categoryId: 'cat-a', deletedAt: createdAt)],
        transactions: [
          transaction(id: '1', categoryId: 'cat-a', deletedAt: createdAt),
          transaction(id: '2', categoryId: 'cat-a', amountMinor: 300),
        ],
      );

      expect(result.totalsFor('USD')!.expenseMinor, 300);
      expect(result.budgetProgress, isEmpty);
    });
  });

  group('overflow safety', () {
    test('budget percent cannot wrap to a negative number', () {
      const progress = BudgetProgress(
        budgetId: 'b-1',
        categoryId: 'cat-a',
        categoryName: 'Food',
        currency: 'USD',
        limitMinor: 1,
        spentMinor: 0x7FFFFFFFFFFFFFFF,
      );

      expect(progress.percent, isNotNull);
      expect(progress.percent!, greaterThan(0));
    });

    test('totals saturate instead of wrapping', () {
      const huge = 0x7FFFFFFFFFFFFFFF;
      final result = summary(
        transactions: [
          transaction(id: '1', kind: 'income', amountMinor: huge),
          transaction(id: '2', kind: 'income', amountMinor: huge),
        ],
      );

      expect(result.totalsFor('USD')!.incomeMinor, greaterThan(0));
    });
  });
}
