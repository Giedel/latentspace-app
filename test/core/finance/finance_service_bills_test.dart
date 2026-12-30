import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/bill_schedule.dart';
import 'package:latentspace/core/finance/finance_errors.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<FinanceBill> rent({String? categoryId, DateTime? dueOn}) =>
      service.createBill(
        name: ' Rent ',
        amountMinor: 120000,
        currency: 'USD',
        frequency: BillFrequency.monthly,
        dueOn: dueOn ?? DateTime.utc(2026, 1, 31, 15),
        categoryId: categoryId,
      );

  Future<List<FinanceTransaction>> transactions() =>
      database.financeTransactionDao.getActiveTransactions();

  test('a bill is only a plan', () async {
    final bill = await rent();
    expect(bill.name, 'Rent');
    expect(bill.nextDueOn.toUtc(), DateTime.utc(2026, 1, 31));
    expect(bill.showOnCalendar, isTrue);
    expect(await transactions(), isEmpty);
  });

  test('refuses invalid values', () async {
    Future<FinanceBill> bill({
      String name = 'Rent',
      int amount = 1,
      String currency = 'USD',
      String? category,
    }) => service.createBill(
      name: name,
      amountMinor: amount,
      currency: currency,
      frequency: BillFrequency.weekly,
      dueOn: base,
      categoryId: category,
    );
    for (final (create, code) in [
      (() => bill(name: ' '), FinanceErrorCode.invalidName),
      (
        () => bill(name: 'x' * (FinanceService.maxNameLength + 1)),
        FinanceErrorCode.invalidName,
      ),
      (() => bill(amount: 0), FinanceErrorCode.invalidAmount),
      (() => bill(currency: 'usd'), FinanceErrorCode.invalidCurrency),
      (() => bill(category: 'missing'), FinanceErrorCode.categoryNotFound),
    ]) {
      await expectLater(create(), throwsFinance(code));
    }
    expect(await service.listActiveBills(), isEmpty);
  });

  test('paying adds the expense and moves the due date on', () async {
    final category = await service.createCategory(
      name: 'Housing',
      kind: 'expense',
    );
    final bill = await rent(categoryId: category.id);

    final payment = await service.payBill(
      bill.id,
      paidOn: DateTime.utc(2026, 1, 30),
    );

    expect(payment.bill.nextDueOn.toUtc(), DateTime.utc(2026, 2, 28));
    final expense = (await transactions()).single;
    expect(expense.kind, 'expense');
    expect(expense.amountMinor, 120000);
    expect(expense.categoryId, category.id);
    expect(expense.note, 'Rent');
    expect(expense.occurredAt.toUtc(), DateTime.utc(2026, 1, 30));

    final next = await service.payBill(bill.id);
    expect(next.bill.nextDueOn.toUtc(), DateTime.utc(2026, 3, 31));
  });

  test('a second tap does not pay the next month', () async {
    final bill = await rent();
    await service.payBill(bill.id, expectedDueOn: bill.nextDueOn);
    await expectLater(
      service.payBill(bill.id, expectedDueOn: bill.nextDueOn),
      throwsFinance(FinanceErrorCode.billAlreadyPaid),
    );
    expect(await transactions(), hasLength(1));
  });

  test('a payment can be taken back', () async {
    final bill = await rent();
    final payment = await service.payBill(bill.id);
    await service.undoBillPayment(payment);
    expect(await transactions(), isEmpty);
    expect((await service.getBill(bill.id))!.nextDueOn, bill.nextDueOn);
  });

  test('an old payment is not taken back after a newer one', () async {
    final bill = await rent();
    final first = await service.payBill(bill.id);
    await service.payBill(bill.id);
    await expectLater(
      service.undoBillPayment(first),
      throwsFinance(FinanceErrorCode.conflictingArguments),
    );
    expect(await transactions(), hasLength(2));
  });

  test('a deleted category does not stop a payment', () async {
    final category = await service.createCategory(
      name: 'Housing',
      kind: 'expense',
    );
    final bill = await rent(categoryId: category.id);
    await service.deleteCategory(category.id);
    final payment = await service.payBill(bill.id);
    expect(payment.transaction.categoryId, isNull);
  });

  test('a new due date starts the pattern again', () async {
    final bill = await rent();
    await service.payBill(bill.id);
    final moved = await service.updateBill(
      bill.id,
      dueOn: DateTime.utc(2026, 3, 15),
    );
    expect(moved.firstDueOn.toUtc(), DateTime.utc(2026, 3, 15));
    final paid = await service.payBill(bill.id);
    expect(paid.bill.nextDueOn.toUtc(), DateTime.utc(2026, 4, 15));
  });

  test('renaming keeps the pattern', () async {
    final bill = await rent();
    await service.payBill(bill.id);
    final renamed = await service.updateBill(bill.id, name: 'Flat');
    expect(renamed.firstDueOn, bill.firstDueOn);
    expect(renamed.nextDueOn.toUtc(), DateTime.utc(2026, 2, 28));
  });

  test('due dates in a range leave out what is paid', () async {
    final bill = await rent();
    final range = (DateTime.utc(2026, 1), DateTime.utc(2026, 4));
    expect(service.billDueDates(bill, range.$1, range.$2), [
      DateTime.utc(2026, 1, 31),
      DateTime.utc(2026, 2, 28),
      DateTime.utc(2026, 3, 31),
    ]);
    final paid = (await service.payBill(bill.id)).bill;
    expect(service.billDueDates(paid, range.$1, range.$2), [
      DateTime.utc(2026, 2, 28),
      DateTime.utc(2026, 3, 31),
    ]);
  });

  test('is deleted, restored and erased', () async {
    final bill = await rent();
    await expectLater(
      service.eraseBill(bill.id),
      throwsFinance(FinanceErrorCode.billNotFound),
    );
    await service.deleteBill(bill.id);
    expect(await service.listActiveBills(), isEmpty);
    await expectLater(
      service.payBill(bill.id),
      throwsFinance(FinanceErrorCode.billNotFound),
    );
    await service.restoreBill(bill.id);
    expect(await service.listActiveBills(), hasLength(1));
    await service.deleteBill(bill.id);
    await service.eraseBill(bill.id);
    expect(await database.select(database.financeBills).get(), isEmpty);
  });

  test('is found by the words someone uses', () async {
    final bill = await rent();
    final found = await service.findBills('the rent bill');
    expect(found.isCertain, isTrue);
    expect(found.items.single.id, bill.id);
  });
}
