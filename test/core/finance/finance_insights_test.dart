import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_insights.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<void> spend(
    int amount,
    DateTime day, {
    String? category,
    String currency = 'USD',
    String kind = 'expense',
  }) => service.createTransaction(
    kind: kind,
    amountMinor: amount,
    currency: currency,
    categoryId: category,
    occurredAt: day,
  );

  Future<String> category(String name, {int? budget}) async {
    final id = (await service.createCategory(name: name, kind: 'expense')).id;
    if (budget != null) {
      await service.createBudget(
        categoryId: id,
        amountMinor: budget,
        currency: 'USD',
      );
    }
    return id;
  }

  // The service's today is 15 January 2026.
  final january = DateTime.utc(2026);

  Future<CurrencyInsights> usd([DateTime? month]) async =>
      (await service.getInsights(month ?? january)).of('USD')!;

  test('nothing stored gives nothing', () async {
    expect((await service.getInsights(january)).currencies, isEmpty);
  });

  test('the last six months, empty ones too', () async {
    await spend(100, DateTime.utc(2026, 1, 1));
    await spend(900, DateTime.utc(2025, 11, 30), kind: 'income');
    await spend(50, DateTime.utc(2025, 8, 1));
    await spend(1, DateTime.utc(2025, 7, 31));

    final months = (await usd()).months;

    expect(months.map((flow) => flow.month), [
      for (final month in [8, 9, 10, 11, 12]) DateTime.utc(2025, month),
      january,
    ]);
    expect(months.map((flow) => flow.expenseMinor), [50, 0, 0, 0, 0, 100]);
    expect(months.map((flow) => flow.incomeMinor), [0, 0, 0, 900, 0, 0]);
  });

  test('shares are sorted and add up to 100', () async {
    final food = await category('Food');
    final travel = await category('Travel');
    final gone = await category('Gone');
    await spend(100, january, category: food);
    await spend(100, january, category: travel);
    await spend(60, january, category: gone);
    await spend(40, january);
    await service.deleteCategory(gone);

    final shares = (await usd()).shares;

    expect(shares.map((share) => share.expenseMinor), [100, 100, 100]);
    expect(shares.map((share) => share.categoryName), [null, 'Food', 'Travel']);
    expect(shares.map((share) => share.percent), [34, 33, 33]);
  });

  test('a running month is compared with the same days before', () async {
    await spend(200, DateTime.utc(2025, 12, 15));
    await spend(1000, DateTime.utc(2025, 12, 16));
    await spend(150, DateTime.utc(2026, 1, 10));

    final change = (await usd()).change!;

    expect(change.isSameDays, isTrue);
    expect(change.previousMinor, 200);
    expect(change.percent, -25);
  });

  test('a past month is compared with the whole month before', () async {
    await spend(200, DateTime.utc(2025, 11, 30));
    await spend(500, DateTime.utc(2025, 12, 1));

    final change = (await usd(DateTime.utc(2025, 12))).change!;

    expect(change.isSameDays, isFalse);
    expect(change.percent, 150);
    expect((await usd(DateTime.utc(2025, 11))).change, isNull);
  });

  test('the last days of a long month use all of a short one', () async {
    now = DateTime.utc(2026, 3, 31, 12);
    await spend(100, DateTime.utc(2026, 2, 28));
    await spend(100, DateTime.utc(2026, 3, 30));
    final change = (await usd(DateTime.utc(2026, 3))).change!;
    expect(change.previousMinor, 100);
    expect(change.isSameDays, isFalse);
  });

  test('safe to spend divides what the budgets leave', () async {
    final food = await category('Food', budget: 1000);
    final fun = await category('Fun', budget: 100);
    await spend(150, january, category: food);
    await spend(300, january, category: fun);

    final safe = (await usd()).safeToSpend!;

    expect(safe.leftMinor, 850, reason: 'a used up budget takes nothing away');
    expect(safe.daysLeft, 17, reason: 'today counts');
    expect(safe.perDayMinor, 50);
    expect((await usd(DateTime.utc(2025, 12))).safeToSpend, isNull);
  });

  test('without a budget nothing is called safe', () async {
    await spend(150, january);
    expect((await usd()).safeToSpend, isNull);
  });

  test('currencies stay apart', () async {
    await spend(100, january);
    await spend(700, january, currency: 'EUR');
    final insights = await service.getInsights(january);
    expect(insights.currencies.map((item) => item.currency), ['EUR', 'USD']);
    expect(insights.of('EUR')!.months.last.expenseMinor, 700);
    expect(insights.of('USD')!.months.last.expenseMinor, 100);
    expect(insights.of('GBP'), isNull);
  });
}
