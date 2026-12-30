import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_errors.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<FinanceGoal> trip({int saved = 0}) => service.createGoal(
    name: ' Trip ',
    targetMinor: 1000,
    currency: 'USD',
    savedMinor: saved,
    targetDate: DateTime.utc(2026, 6, 1, 9),
  );

  test('stores a goal with a calendar date', () async {
    final goal = await trip(saved: 10);
    expect(goal.name, 'Trip');
    expect(goal.savedMinor, 10);
    expect(goal.targetDate!.toUtc(), DateTime.utc(2026, 6));
  });

  test('money goes in and out, but never below zero', () async {
    final goal = await trip();
    expect((await service.addToGoal(goal.id, 300)).savedMinor, 300);
    expect((await service.addToGoal(goal.id, -100)).savedMinor, 200);
    for (final amount in [
      0,
      -201,
      FinanceService.maxAmountMinor,
      FinanceService.maxAmountMinor + 1,
    ]) {
      await expectLater(
        service.addToGoal(goal.id, amount),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
    }
    expect((await service.getGoal(goal.id))!.savedMinor, 200);
    expect(
      await database.financeTransactionDao.getActiveTransactions(),
      isEmpty,
    );
  });

  test('more than the target can be saved', () async {
    final goal = await trip();
    expect((await service.addToGoal(goal.id, 1500)).savedMinor, 1500);
  });

  test('refuses invalid values', () async {
    Future<FinanceGoal> goal({
      String name = 'Trip',
      int target = 1,
      int saved = 0,
      String currency = 'USD',
    }) => service.createGoal(
      name: name,
      targetMinor: target,
      currency: currency,
      savedMinor: saved,
    );
    for (final (create, code) in [
      (() => goal(name: ''), FinanceErrorCode.invalidName),
      (() => goal(target: 0), FinanceErrorCode.invalidAmount),
      (() => goal(saved: -1), FinanceErrorCode.invalidAmount),
      (() => goal(currency: 'US'), FinanceErrorCode.invalidCurrency),
    ]) {
      await expectLater(create(), throwsFinance(code));
    }
  });

  test('the date can be removed and other values stay', () async {
    final goal = await trip(saved: 5);
    final changed = await service.updateGoal(
      goal.id,
      targetMinor: 2000,
      clearTargetDate: true,
    );
    expect(changed.targetDate, isNull);
    expect(changed.targetMinor, 2000);
    expect(changed.savedMinor, 5);
    await expectLater(
      service.updateGoal(goal.id, targetDate: base, clearTargetDate: true),
      throwsFinance(FinanceErrorCode.conflictingArguments),
    );
  });

  test('is deleted, restored and erased', () async {
    final goal = await trip();
    await service.deleteGoal(goal.id);
    await expectLater(
      service.addToGoal(goal.id, 1),
      throwsFinance(FinanceErrorCode.goalNotFound),
    );
    await service.restoreGoal(goal.id);
    expect(await service.listActiveGoals(), hasLength(1));
    await service.deleteGoal(goal.id);
    await service.eraseGoal(goal.id);
    expect(await database.select(database.financeGoals).get(), isEmpty);
  });
}
