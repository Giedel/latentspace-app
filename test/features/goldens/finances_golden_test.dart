import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/settings/controllers/currency_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

Future<void> _seed(FinanceService finance) async {
  final expenses = [
    for (final category in await finance.listActiveCategories())
      if (category.kind == 'expense') category.id,
  ];
  final income = (await finance.listActiveCategories())
      .firstWhere((category) => category.kind == 'income')
      .id;
  for (var back = 5; back >= 0; back--) {
    final month = DateTime(sampleNow.year, sampleNow.month - back);
    await finance.createTransaction(
      kind: 'income',
      amountMinor: 310000 + back * 9000,
      currency: 'EUR',
      categoryId: income,
      note: 'Salary',
      occurredAt: month,
    );
    for (final (index, id) in expenses.take(7).indexed) {
      await finance.createTransaction(
        kind: 'expense',
        amountMinor: 70000 ~/ (index + 1) + back * 1700,
        currency: 'EUR',
        categoryId: id,
        occurredAt: DateTime(month.year, month.month, index + 2),
      );
    }
  }
  for (final (index, limit) in [90000, 38000, 20000].indexed) {
    await finance.createBudget(
      categoryId: expenses[index],
      amountMinor: limit,
      currency: 'EUR',
    );
  }
  for (final (name, amount, day) in [
    ('Rent', 95000, 10),
    ('Music', 1099, 20),
  ]) {
    await finance.createBill(
      name: name,
      amountMinor: amount,
      currency: 'EUR',
      frequency: BillFrequency.monthly,
      dueOn: DateTime(sampleNow.year, sampleNow.month, day),
    );
  }
  await finance.createGoal(
    name: 'Lisbon trip',
    targetMinor: 120000,
    savedMinor: 78000,
    currency: 'EUR',
    targetDate: DateTime(2026, 5),
  );
}

/// The whole Finances page on a phone and on a large window, in light and dark.
///
/// After an intended change, run this file with `--update-goldens` and look at
/// every image before committing it.
void main() {
  for (final (name, size) in [
    ('phone', const Size(420, 2700)),
    ('desktop', const Size(1200, 1750)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('finances, $name, ${brightness.name}', (tester) async {
        await tester.runAsync(loadGoldenFonts);
        useGoldenSurface(tester, size);
        final AppDatabase database = createTestDatabase();
        addTearDown(database.close);
        final finance = FinanceService(
          categories: database.financeCategoryDao,
          transactions: database.financeTransactionDao,
          budgets: database.financeBudgetDao,
          clock: () => sampleNow,
        );
        await _seed(finance);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              // The currency of the sample data.
              defaultCurrencyProvider.overrideWith(
                () => CurrencyController(initial: 'EUR'),
              ),
              appDatabaseProvider.overrideWithValue(database),
              financeServiceProvider.overrideWithValue(finance),
              financeClockProvider.overrideWithValue(() => sampleNow),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: brightness == Brightness.light
                  ? AppTheme.lightTheme
                  : AppTheme.darkTheme,
              home: const Scaffold(body: FinancesPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'images/finances_full_${name}_${brightness.name}.png',
          ),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      });
    }
  }
}
