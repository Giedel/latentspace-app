import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/finances/pages/finances_page.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

/// Charts, filters, bills and goals of the Finances page.
void main() {
  late AppDatabase database;
  late FinanceService finance;
  final now = DateTime(2026, 12, 22, 10);

  setUp(() {
    database = createTestDatabase();
    finance = FinanceService(
      categories: database.financeCategoryDao,
      transactions: database.financeTransactionDao,
      budgets: database.financeBudgetDao,
      clock: () => now,
    );
  });

  tearDown(() => database.close());

  Future<void> pump(
    WidgetTester tester, {
    double width = 520,
    double height = 1400,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          financeServiceProvider.overrideWithValue(finance),
          financeClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: FinancesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<FinanceTransaction> spend(
    String note,
    int minor, {
    String? categoryId,
    DateTime? on,
    String kind = 'expense',
  }) => finance.createTransaction(
    kind: kind,
    amountMinor: minor,
    currency: 'USD',
    categoryId: categoryId,
    note: note,
    occurredAt: on ?? DateTime(2026, 12, 5),
  );

  testWidgets('compares with the month before and says what is safe to spend', (
    tester,
  ) async {
    final food = await finance.createCategory(name: 'Food', kind: 'expense');
    await finance.createBudget(
      categoryId: food.id,
      amountMinor: 30000,
      currency: 'USD',
    );
    await spend('Shop', 20000, categoryId: food.id);
    await spend('Shop', 40000, on: DateTime(2026, 11, 5));
    await pump(tester);

    expect(
      find.text('50% less spent than by this day in November'),
      findsOneWidget,
    );
    // $100 for the 22nd to the 31st.
    expect(
      find.descendant(
        of: key('finances-safe-to-spend-USD'),
        matching: find.text(r'$10.00'),
      ),
      findsOneWidget,
    );
    expect(find.text(r'$100.00 left in your budgets for 10 days'), findsOne);
    await close(tester);
  });

  testWidgets('a part of the chart lists its transactions until tapped again', (
    tester,
  ) async {
    final food = await finance.createCategory(name: 'Food', kind: 'expense');
    await spend('Cheese', 7500, categoryId: food.id);
    await spend('Taxi', 2500);
    await pump(tester);

    await tap(tester, key('finances-slice-Food'));
    expect(find.text('Cheese'), findsOneWidget);
    expect(find.text('Taxi'), findsNothing);
    await tap(tester, key('finances-slice-Food'));
    expect(find.text('Taxi'), findsOneWidget);

    // The ring starts at the top with the largest part, so left of the top is
    // the last one.
    await tester.ensureVisible(key('finances-donut'));
    await tester.pumpAndSettle();
    final ring = tester.getRect(key('finances-donut'));
    await tester.tapAt(ring.topCenter + const Offset(-20, 12));
    await tester.pumpAndSettle();
    expect(find.text('Cheese'), findsNothing);
    expect(find.text('Taxi'), findsOneWidget);

    // Its category may not exist in another month.
    await tap(tester, key('finances-month-previous'));
    await tap(tester, key('finances-month-next'));
    expect(find.text('Cheese'), findsOneWidget);
    await close(tester);
  });

  testWidgets('searches and filters by kind', (tester) async {
    await spend('Rent', 7500);
    await spend('Salary', 9900, kind: 'income');
    await pump(tester);

    await tap(tester, key('finances-filter-income'));
    expect(find.text('Rent'), findsNothing);
    await tester.enterText(key('finances-search'), 'rent');
    await tester.pumpAndSettle();
    expect(find.text('No matching transactions.'), findsOneWidget);
    await tap(tester, find.text('Clear filter'));
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a long month starts with the newest transactions', (
    tester,
  ) async {
    for (var day = 1; day <= 12; day++) {
      await spend('Day $day', 100, on: DateTime(2026, 12, day));
    }
    await pump(tester);
    expect(find.text('Day 12'), findsOneWidget);
    expect(find.text('Day 1'), findsNothing);
    await tap(tester, find.text('Show all 12'));
    expect(find.text('Day 1'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the six months show the figures of the tapped one', (
    tester,
  ) async {
    await spend('Now', 7500);
    await spend('Then', 4200, on: DateTime(2026, 10, 5));
    await pump(tester);
    final chart = key('finances-cash-flow-USD');
    Finder inChart(String text) => find.descendant(
      of: chart,
      matching: find.textContaining(text, findRichText: true),
    );
    expect(inChart(r'Expenses $75.00'), findsOneWidget);
    await tap(tester, key('finances-flow-3'));
    expect(inChart('October 2026'), findsOneWidget);
    expect(inChart(r'Expenses $42.00'), findsOneWidget);
    await close(tester);
  });

  testWidgets('adds a bill, pays it once and undoes the payment', (
    tester,
  ) async {
    await spend('Start', 100);
    await pump(tester);
    await tap(tester, find.text('Add bill'));
    await tap(tester, key('finance-form-save'));
    expect(find.text('Give the bill a name.'), findsOneWidget);
    await tester.enterText(key('finance-name-field'), 'Internet');
    await tester.enterText(key('finance-amount-field'), '39.90');
    await tap(tester, key('finance-form-save'));

    var bill = (await finance.listActiveBills()).single;
    expect(bill.amountMinor, 3990);
    expect(bill.nextDueOn, DateTime.utc(2026, 12, 22));
    expect(find.textContaining('Due Today · Every month'), findsOneWidget);

    await tap(tester, key('finance-bill-pay-${bill.id}'));
    bill = (await finance.listActiveBills()).single;
    expect(bill.nextDueOn, DateTime.utc(2027, 1, 22));
    expect(await finance.listTransactions(), hasLength(2));

    await tap(tester, find.text('Undo'));
    bill = (await finance.listActiveBills()).single;
    expect(bill.nextDueOn, DateTime.utc(2026, 12, 22));
    expect(await finance.listTransactions(), hasLength(1));
    await close(tester);
  });

  testWidgets('renaming a bill of the 31st keeps its pattern', (tester) async {
    final bill = await finance.createBill(
      name: 'Rent',
      amountMinor: 90000,
      currency: 'USD',
      frequency: BillFrequency.monthly,
      dueOn: DateTime(2026, 12, 31),
    );
    await finance.payBill(bill.id);
    await finance.payBill(bill.id);
    // February has no 31st, so the date shown is the 28th.
    expect(
      (await finance.getBill(bill.id))!.nextDueOn,
      DateTime.utc(2027, 2, 28),
    );
    await pump(tester);
    await tap(tester, key('finance-bill-${bill.id}'));
    await tester.enterText(key('finance-name-field'), 'Flat');
    await tap(tester, key('finance-form-save'));

    await finance.payBill(bill.id);
    final stored = (await finance.getBill(bill.id))!;
    expect(stored.name, 'Flat');
    expect(stored.nextDueOn, DateTime.utc(2027, 3, 31));
    await close(tester);
  });

  testWidgets('deletes a bill after a question, with undo', (tester) async {
    final bill = await finance.createBill(
      name: 'Rent',
      amountMinor: 90000,
      currency: 'USD',
      frequency: BillFrequency.monthly,
      dueOn: DateTime(2026, 12, 1),
    );
    await pump(tester);
    expect(find.text('Overdue'), findsOneWidget);
    await tap(tester, key('finance-bill-${bill.id}'));
    await tap(tester, key('finance-form-delete'));
    await tap(tester, key('finance-delete-confirm'));
    expect(await finance.listActiveBills(), isEmpty);
    await tap(tester, find.text('Undo'));
    expect(await finance.listActiveBills(), hasLength(1));
    await close(tester);
  });

  testWidgets('adds a goal and changes what is saved', (tester) async {
    await spend('Start', 100);
    await pump(tester);
    await tap(tester, find.text('Add goal'));
    await tester.enterText(key('finance-name-field'), 'Bike');
    await tester.enterText(key('finance-amount-field'), '800');
    await tap(tester, key('finance-date-add'));
    await tap(tester, key('finance-form-save'));
    final id = (await finance.listActiveGoals()).single.id;
    Future<int> saved() async => (await finance.getGoal(id))!.savedMinor;

    Future<void> change(String amount, {bool out = false}) async {
      await tap(tester, key('finance-goal-add-$id'));
      if (out) await tap(tester, find.text('Take out'));
      await tester.enterText(key('finance-amount-field'), amount);
      await tap(tester, key('finance-form-save'));
    }

    await change('799.99');
    expect(await saved(), 79999);
    expect(find.text('99%'), findsOneWidget);
    await change('900', out: true);
    expect(
      find.text('You cannot take out more than is saved.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Cancel'));
    await change('0.01');
    expect(find.text('Reached'), findsOneWidget);
    expect((await finance.getGoal(id))!.targetDate, DateTime.utc(2027, 6, 22));
    await close(tester);
  });

  testWidgets('a month without anything still shows earlier ones', (
    tester,
  ) async {
    await spend('Then', 4200, on: DateTime(2026, 10, 5));
    await pump(tester);
    expect(find.text('No finances yet'), findsNothing);
    expect(find.text('No activity in December 2026.'), findsOneWidget);
    expect(key('finances-cash-flow-USD'), findsOneWidget);
    await close(tester);
  });

  testWidgets('everything fits with large text, with full touch targets', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final food = await finance.createCategory(
      name: 'A category with quite a long name',
      kind: 'expense',
    );
    await finance.createBudget(
      categoryId: food.id,
      amountMinor: 30000,
      currency: 'USD',
    );
    await spend('Shop', 123456789, categoryId: food.id);
    await finance.createBill(
      name: 'A bill with quite a long name',
      amountMinor: 123456789,
      currency: 'USD',
      frequency: BillFrequency.yearly,
      dueOn: DateTime(2026, 12, 1),
    );
    await finance.createGoal(
      name: 'A goal with quite a long name',
      targetMinor: 123456789,
      currency: 'USD',
      targetDate: DateTime(2027, 6, 1),
    );
    for (final width in [360.0, 700.0, 1100.0]) {
      for (final scale in [1.0, 2.0]) {
        // Tall enough for the whole page, because a card that is half out of
        // view would count as too small.
        await pump(tester, width: width, height: 6000, textScale: scale);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
    handle.dispose();
    await close(tester);
  });
}
