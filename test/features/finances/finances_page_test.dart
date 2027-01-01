import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/finance/exchange_rate_service.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/finances/models/finance_month_data.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/settings/controllers/currency_controller.dart';
import 'package:latentspace/features/shell/pages/app_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase database;
  late FinanceService finance;
  late DateTime now;

  setUp(() {
    database = createTestDatabase();
    now = DateTime(2026, 12, 22, 10);
    finance = FinanceService(
      categories: database.financeCategoryDao,
      transactions: database.financeTransactionDao,
      budgets: database.financeBudgetDao,
      clock: () => now,
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<FinanceCategory> seedCategory(
    String name, {
    String kind = 'expense',
  }) async {
    for (final category in await finance.listActiveCategories()) {
      if (category.name == name) return category;
    }
    return finance.createCategory(name: name, kind: kind);
  }

  Future<FinanceTransaction> seedTransaction({
    required int amountMinor,
    String kind = 'expense',
    String currency = 'USD',
    String? categoryId,
    String note = '',
    DateTime? occurredAt,
  }) {
    return finance.createTransaction(
      kind: kind,
      amountMinor: amountMinor,
      currency: currency,
      categoryId: categoryId,
      note: note,
      occurredAt: occurredAt ?? DateTime(2026, 12, 5),
    );
  }

  Future<void> pumpFinances(
    WidgetTester tester, {
    List<Override> overrides = const [],
    double textScale = 1,
    Widget home = const Scaffold(body: FinancesPage()),
  }) async {
    tester.view.physicalSize = const Size(520, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          financeClockProvider.overrideWithValue(() => now),
          ...overrides,
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> disposeApp(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openTransactionForm(WidgetTester tester) async {
    await tapVisible(tester, find.byKey(const ValueKey('finances-add-fab')));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('finances-add-transaction')),
    );
  }

  Finder inSummary(String text) => find.descendant(
    of: find.byKey(const ValueKey('finances-summary')),
    matching: find.textContaining(text),
  );

  testWidgets('shows centered empty cards for every section when empty', (
    tester,
  ) async {
    await pumpFinances(tester);

    expect(find.text('Summary'), findsOneWidget);
    // Net, income and expenses.
    expect(inSummary(r'$0.00'), findsNWidgets(3));
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('No transactions this month.'), findsOneWidget);
    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('Recurring bills'), findsOneWidget);
    expect(find.text('Savings goals'), findsOneWidget);
    expect(find.text('Add transaction'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('shows the month summary with formatted totals', (tester) async {
    final salary = await seedCategory('Freelance', kind: 'income');
    await seedTransaction(
      kind: 'income',
      amountMinor: 250000,
      categoryId: salary.id,
      note: 'Paycheck',
    );
    await seedTransaction(amountMinor: 120000, note: 'Rent');

    await pumpFinances(tester);

    expect(inSummary('Income'), findsOneWidget);
    expect(inSummary('Expenses'), findsOneWidget);
    expect(inSummary(r'$2,500.00'), findsOneWidget);
    expect(inSummary(r'$1,200.00'), findsOneWidget);
    expect(inSummary(r'$1,300.00'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('groups transactions by day', (tester) async {
    await seedTransaction(
      amountMinor: 1000,
      note: 'Today coffee',
      occurredAt: DateTime(2026, 12, 22),
    );
    await seedTransaction(
      amountMinor: 2000,
      note: 'Yesterday lunch',
      occurredAt: DateTime(2026, 12, 21),
    );

    await pumpFinances(tester);

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today coffee'), findsOneWidget);
    expect(find.text('Yesterday lunch'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Today coffee')).dy,
      lessThan(tester.getTopLeft(find.text('Yesterday lunch')).dy),
    );

    await disposeApp(tester);
  });

  testWidgets('switches months with the arrows', (tester) async {
    await seedTransaction(
      amountMinor: 1000,
      note: 'December entry',
      occurredAt: DateTime(2026, 12, 5),
    );
    await seedTransaction(
      amountMinor: 2000,
      note: 'November entry',
      occurredAt: DateTime(2026, 11, 5),
    );

    await pumpFinances(tester);
    String? shownMonth() => tester
        .widget<Text>(find.byKey(const ValueKey('finances-month-label')))
        .data;

    expect(shownMonth(), 'December 2026');
    expect(find.text('December entry'), findsOneWidget);
    expect(find.text('November entry'), findsNothing);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('finances-month-previous')),
    );

    expect(shownMonth(), 'November 2026');
    expect(find.text('November entry'), findsOneWidget);
    expect(find.text('December entry'), findsNothing);

    await tapVisible(tester, find.byKey(const ValueKey('finances-month-next')));

    expect(shownMonth(), 'December 2026');
    expect(find.text('December entry'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('shows a safe error state without raw exception text', (
    tester,
  ) async {
    await pumpFinances(
      tester,
      overrides: [
        financeMonthDataProvider.overrideWith(
          (ref) => Future<FinanceMonthData>.error(
            StateError('raw database failure'),
          ),
        ),
      ],
    );

    expect(find.text('Your finances could not be loaded'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('raw database failure'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('flags uncategorized spending and amounts without a rate', (
    tester,
  ) async {
    await seedTransaction(amountMinor: 1000, currency: 'USD', note: 'Cash');
    await seedTransaction(
      amountMinor: 2000,
      currency: 'EUR',
      note: 'Cafe',
      occurredAt: DateTime(2026, 12, 6),
    );

    await pumpFinances(
      tester,
      overrides: [exchangeRatesProvider.overrideWith((ref) async => null)],
    );

    expect(
      find.text(
        'Some spending has no category, so category totals are incomplete.',
      ),
      findsOneWidget,
    );
    expect(inSummary(r'$10.00'), findsNWidgets(2));
    expect(
      find.text(
        'Amounts in EUR are not included, because no exchange rate is '
        'available.',
      ),
      findsOneWidget,
    );

    await disposeApp(tester);
  });

  testWidgets('converts other currencies when there is a rate', (tester) async {
    await seedTransaction(amountMinor: 1000, currency: 'USD', note: 'Cash');
    await seedTransaction(amountMinor: 2000, currency: 'EUR', note: 'Cafe');

    await pumpFinances(
      tester,
      overrides: [
        exchangeRatesProvider.overrideWith(
          (ref) async => ExchangeRatesSnapshot(
            baseCurrency: 'USD',
            rates: const {'EUR': 0.5},
            updatedAtUtc: now.toUtc(),
          ),
        ),
      ],
    );

    // $10 and 20 euro at 2 dollars each.
    expect(inSummary(r'$50.00'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('finances-left-out')), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('adds a transaction from the sheet', (tester) async {
    await pumpFinances(tester);

    await openTransactionForm(tester);

    expect(find.text('New transaction'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('finance-amount-field')),
      '12.34',
    );
    await tapVisible(tester, find.byKey(const ValueKey('finance-save')));

    expect(find.text('−\$12.34'), findsOneWidget);
    final rows = await database.financeTransactionDao.getActiveTransactions();
    expect(rows.single.amountMinor, 1234);
    expect(rows.single.currency, 'USD');
    expect(rows.single.kind, 'expense');

    await disposeApp(tester);
  });

  testWidgets('adds a categorized income from the sheet', (tester) async {
    final salary = await seedCategory('Freelance', kind: 'income');
    await pumpFinances(tester);

    await openTransactionForm(tester);
    await tester.tap(find.byKey(const ValueKey('finance-kind-income')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('finance-amount-field')),
      '2,500',
    );
    await tester.tap(find.byKey(const ValueKey('finance-category-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freelance').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('finance-save')));

    expect(find.text('+\$2,500.00'), findsOneWidget);
    final rows = await database.financeTransactionDao.getActiveTransactions();
    expect(rows.single.kind, 'income');
    expect(rows.single.categoryId, salary.id);

    await disposeApp(tester);
  });

  testWidgets('edits a transaction from its row', (tester) async {
    final transaction = await seedTransaction(amountMinor: 500, note: 'Coffee');

    await pumpFinances(tester);
    await tapVisible(
      tester,
      find.byKey(ValueKey('finance-transaction-${transaction.id}')),
    );

    expect(find.text('Edit transaction'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('finance-note-field')),
      'Latte',
    );
    await tester.enterText(
      find.byKey(const ValueKey('finance-amount-field')),
      '6.50',
    );
    await tapVisible(tester, find.byKey(const ValueKey('finance-save')));

    expect(find.text('Latte'), findsOneWidget);
    expect(find.text('Coffee'), findsNothing);
    final row = await database.financeTransactionDao.findById(transaction.id);
    expect(row!.amountMinor, 650);
    expect(row.note, 'Latte');

    await disposeApp(tester);
  });

  testWidgets('deletes a transaction only after confirmation', (tester) async {
    final transaction = await seedTransaction(amountMinor: 500, note: 'Coffee');

    await pumpFinances(tester);
    await tapVisible(
      tester,
      find.byKey(ValueKey('finance-transaction-${transaction.id}')),
    );
    await tapVisible(tester, find.byKey(const ValueKey('finance-delete')));

    expect(find.text('Delete transaction?'), findsOneWidget);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('finance-delete-cancel')),
    );

    var row = await database.financeTransactionDao.findById(transaction.id);
    expect(row!.deletedAt, isNull);

    await tapVisible(tester, find.byKey(const ValueKey('finance-delete')));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('finance-delete-confirm')),
    );

    row = await database.financeTransactionDao.findById(transaction.id);
    expect(row!.deletedAt, isNotNull);
    expect(find.text('No transactions this month.'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('shows budget progress with remaining amount', (tester) async {
    final groceries = await seedCategory('Groceries');
    await finance.createBudget(
      categoryId: groceries.id,
      amountMinor: 50000,
      currency: 'USD',
    );
    await seedTransaction(
      amountMinor: 12345,
      categoryId: groceries.id,
      occurredAt: DateTime(2026, 12, 10),
    );

    await pumpFinances(tester);

    expect(find.text('Groceries'), findsWidgets);
    expect(find.textContaining(r'$123.45 of $500.00'), findsOneWidget);
    expect(find.text(r'$376.55 left'), findsOneWidget);
    expect(find.text('24%'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('adds a budget from the budget sheet', (tester) async {
    await seedCategory('Subscriptions');
    await pumpFinances(tester);

    await tapVisible(tester, find.text('Add budget'));
    await tester.tap(
      find.byKey(const ValueKey('finance-budget-category-field')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Subscriptions').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('finance-budget-amount-field')),
      '50',
    );
    await tapVisible(tester, find.byKey(const ValueKey('finance-budget-save')));

    expect(find.textContaining(r'$0.00 of $50.00'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    final budgets = await database.financeBudgetDao.getActiveBudgets();
    expect(budgets.single.amountMinor, 5000);

    await disposeApp(tester);
  });

  testWidgets('manages categories: add, rename and delete', (tester) async {
    // The button is in the header of the app.
    await pumpFinances(
      tester,
      overrides: readyAppOverrides(database).skip(1).toList(),
      home: const AppShell(),
    );
    await tapVisible(tester, find.byKey(const ValueKey('nav-finances')));

    await tapVisible(
      tester,
      find.byKey(const ValueKey('finances-manage-categories')),
    );

    await tester.enterText(
      find.byKey(const ValueKey('finance-category-name-field')),
      'Travel',
    );
    await tapVisible(
      tester,
      find.byKey(const ValueKey('finance-category-add')),
    );

    expect(find.text('Travel'), findsOneWidget);
    final category = (await database.financeCategoryDao.getActiveCategories())
        .firstWhere((category) => category.name == 'Travel');

    await tapVisible(
      tester,
      find.byKey(ValueKey('finance-category-edit-${category.id}')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('finance-category-rename-field')),
      'Trips',
    );
    await tapVisible(
      tester,
      find.byKey(const ValueKey('finance-category-rename-save')),
    );

    expect(find.text('Trips'), findsOneWidget);
    expect(find.text('Travel'), findsNothing);

    await tapVisible(
      tester,
      find.byKey(ValueKey('finance-category-delete-${category.id}')),
    );

    expect(find.text('Delete category?'), findsOneWidget);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('finance-delete-confirm')),
    );

    expect(find.text('Trips'), findsNothing);
    final active = await database.financeCategoryDao.getActiveCategories();
    expect(active.where((category) => category.name == 'Trips'), isEmpty);

    await disposeApp(tester);
  });

  testWidgets('shows a safe message when a transaction save fails', (
    tester,
  ) async {
    await pumpFinances(
      tester,
      overrides: [
        financeServiceProvider.overrideWithValue(
          _FailingTransactionService(database),
        ),
      ],
    );

    await openTransactionForm(tester);
    await tester.enterText(
      find.byKey(const ValueKey('finance-amount-field')),
      '10',
    );
    await tapVisible(tester, find.byKey(const ValueKey('finance-save')));

    expect(
      find.text('The transaction could not be saved. Nothing was changed.'),
      findsOneWidget,
    );
    expect(find.textContaining('raw write failure'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);

    await disposeApp(tester);
  });

  testWidgets('stays readable at a large text scale', (tester) async {
    final groceries = await seedCategory('Groceries');
    await finance.createBudget(
      categoryId: groceries.id,
      amountMinor: 50000,
      currency: 'USD',
    );
    await seedTransaction(
      amountMinor: 12345,
      categoryId: groceries.id,
      note: 'Weekly shop',
    );

    await pumpFinances(tester, textScale: 2);

    expect(find.text('Weekly shop'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await disposeApp(tester);
  });
}

class _TestFinanceService extends FinanceService {
  _TestFinanceService(AppDatabase database)
    : super(
        categories: database.financeCategoryDao,
        transactions: database.financeTransactionDao,
        budgets: database.financeBudgetDao,
      );
}

class _FailingTransactionService extends _TestFinanceService {
  _FailingTransactionService(super.database);

  @override
  Future<FinanceTransaction> createTransaction({
    String? id,
    required String kind,
    required int amountMinor,
    required String currency,
    String? categoryId,
    String note = '',
    required DateTime occurredAt,
  }) {
    throw StateError('raw write failure');
  }
}
