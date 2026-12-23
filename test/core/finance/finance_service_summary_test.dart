import 'package:flutter_test/flutter_test.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<void> addExpense(
    DateTime occurredAt, {
    int amountMinor = 100,
    String currency = 'USD',
    String? categoryId,
  }) {
    return service.createTransaction(
      kind: 'expense',
      amountMinor: amountMinor,
      currency: currency,
      categoryId: categoryId,
      occurredAt: occurredAt,
    );
  }

  test('groups a leap February by half-open month boundaries', () async {
    await addExpense(DateTime.utc(2028, 1, 31), amountMinor: 1);
    await addExpense(DateTime.utc(2028, 2, 1), amountMinor: 2);
    await addExpense(DateTime.utc(2028, 2, 29), amountMinor: 4);
    await addExpense(DateTime.utc(2028, 3, 1), amountMinor: 8);

    final february = await service.getMonthSummary(DateTime.utc(2028, 2, 17));
    final january = await service.getMonthSummary(DateTime.utc(2028, 1));

    expect(february.from, DateTime.utc(2028, 2, 1));
    expect(february.to, DateTime.utc(2028, 3, 1));
    expect(february.totalsFor('USD')!.expenseMinor, 6);
    expect(january.totalsFor('USD')!.expenseMinor, 1);
  });

  test('keeps currencies separate and flags more than one', () async {
    await addExpense(DateTime.utc(2026, 1, 5), amountMinor: 1000);
    await addExpense(
      DateTime.utc(2026, 1, 6),
      amountMinor: 2000,
      currency: 'EUR',
    );
    await service.createTransaction(
      kind: 'income',
      amountMinor: 5000,
      currency: 'USD',
      occurredAt: DateTime.utc(2026, 1, 7),
    );

    final summary = await service.getMonthSummary(DateTime.utc(2026, 1));

    expect(summary.hasMultipleCurrencies, isTrue);
    expect(summary.totalsFor('USD')!.expenseMinor, 1000);
    expect(summary.totalsFor('USD')!.incomeMinor, 5000);
    expect(summary.totalsFor('USD')!.netMinor, 4000);
    expect(summary.totalsFor('EUR')!.expenseMinor, 2000);
  });

  test('flags uncategorized spending and resolves category names', () async {
    final category = await service.createCategory(
      name: 'Groceries',
      kind: 'expense',
    );
    await addExpense(DateTime.utc(2026, 1, 5), categoryId: category.id);

    var summary = await service.getMonthSummary(DateTime.utc(2026, 1));
    expect(summary.hasUncategorizedSpending, isFalse);
    expect(summary.categoryTotals.single.categoryName, 'Groceries');

    await addExpense(DateTime.utc(2026, 1, 6));
    summary = await service.getMonthSummary(DateTime.utc(2026, 1));
    expect(summary.hasUncategorizedSpending, isTrue);
  });

  test('a deleted category no longer names its transactions', () async {
    final category = await service.createCategory(
      name: 'Groceries',
      kind: 'expense',
    );
    await addExpense(DateTime.utc(2026, 1, 5), categoryId: category.id);
    await service.deleteCategory(category.id);

    final summary = await service.getMonthSummary(DateTime.utc(2026, 1));

    expect(summary.hasUncategorizedSpending, isTrue);
    expect(summary.categoryTotals.single.categoryName, isNull);
  });

  test('includes progress for active budgets only', () async {
    final category = await service.createCategory(
      name: 'Groceries',
      kind: 'expense',
    );
    final kept = await service.createBudget(
      categoryId: category.id,
      amountMinor: 1000,
      currency: 'USD',
    );
    final removed = await service.createBudget(
      categoryId: (await service.createCategory(
        name: 'Transport',
        kind: 'expense',
      )).id,
      amountMinor: 2000,
      currency: 'USD',
    );
    await service.deleteBudget(removed.id);
    await addExpense(
      DateTime.utc(2026, 1, 5),
      amountMinor: 250,
      categoryId: category.id,
    );

    final summary = await service.getMonthSummary(DateTime.utc(2026, 1));

    expect(summary.budgetProgress.single.budgetId, kept.id);
    expect(summary.budgetProgress.single.spentMinor, 250);
    expect(summary.budgetProgress.single.percent, 25);
  });

  test('an empty month invents no totals', () async {
    final summary = await service.getMonthSummary(DateTime.utc(2026, 1));

    expect(summary.currencyTotals, isEmpty);
    expect(summary.categoryTotals, isEmpty);
    expect(summary.budgetProgress, isEmpty);
    expect(summary.hasUncategorizedSpending, isFalse);
    expect(summary.hasMultipleCurrencies, isFalse);
  });
}
