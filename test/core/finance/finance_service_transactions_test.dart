import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_errors.dart';
import 'package:latentspace/core/finance/finance_service.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<String> createExpenseCategory() async {
    final category = await service.createCategory(
      name: 'Groceries',
      kind: 'expense',
    );
    return category.id;
  }

  group('createTransaction', () {
    test('stores the calendar date as UTC midnight', () async {
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 1234,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 15, 23, 45),
      );

      expect(transaction.occurredAt, DateTime.utc(2026, 1, 15));
      expect(transaction.occurredAt.isUtc, isTrue);
    });

    test('uses the calendar fields of a local date', () async {
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: DateTime(2026, 1, 15, 23, 45),
      );

      expect(transaction.occurredAt, DateTime.utc(2026, 1, 15));
    });

    test('stores an optional category and note', () async {
      final categoryId = await createExpenseCategory();

      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 500,
        currency: 'EUR',
        categoryId: categoryId,
        note: 'Lunch',
        occurredAt: DateTime.utc(2026, 1, 15),
      );

      expect(transaction.categoryId, categoryId);
      expect(transaction.note, 'Lunch');
      expect(transaction.currency, 'EUR');
    });

    test('allows a transaction without a category', () async {
      final transaction = await service.createTransaction(
        kind: 'income',
        amountMinor: 500,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 15),
      );

      expect(transaction.categoryId, isNull);
    });

    test('rejects a zero or negative amount', () async {
      await expectLater(
        service.createTransaction(
          kind: 'expense',
          amountMinor: 0,
          currency: 'USD',
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
      await expectLater(
        service.createTransaction(
          kind: 'expense',
          amountMinor: -1,
          currency: 'USD',
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
    });

    test('rejects malformed currency codes', () async {
      for (final currency in ['usd', 'US', 'US1', '']) {
        await expectLater(
          service.createTransaction(
            kind: 'expense',
            amountMinor: 1,
            currency: currency,
            occurredAt: base,
          ),
          throwsFinance(FinanceErrorCode.invalidCurrency),
          reason: currency,
        );
      }
    });

    test('rejects unknown kinds', () async {
      await expectLater(
        service.createTransaction(
          kind: 'transfer',
          amountMinor: 1,
          currency: 'USD',
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.invalidTransactionKind),
      );
    });

    test('rejects a missing or deleted category', () async {
      await expectLater(
        service.createTransaction(
          kind: 'expense',
          amountMinor: 1,
          currency: 'USD',
          categoryId: 'missing',
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );

      final categoryId = await createExpenseCategory();
      await service.deleteCategory(categoryId);
      await expectLater(
        service.createTransaction(
          kind: 'expense',
          amountMinor: 1,
          currency: 'USD',
          categoryId: categoryId,
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );
    });
  });

  group('updateTransaction', () {
    test('changes only the given fields', () async {
      final categoryId = await createExpenseCategory();
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 10),
      );
      now = base.add(const Duration(days: 1));

      final updated = await service.updateTransaction(
        transaction.id,
        amountMinor: 250,
        currency: 'EUR',
        categoryId: categoryId,
        note: 'Updated',
        occurredAt: DateTime.utc(2026, 2, 20, 8),
      );

      expect(updated.amountMinor, 250);
      expect(updated.currency, 'EUR');
      expect(updated.categoryId, categoryId);
      expect(updated.note, 'Updated');
      expect(updated.occurredAt, DateTime.utc(2026, 2, 20));
      expect(updated.kind, 'expense');
      expect(updated.updatedAt, now);
    });

    test('can clear the category but not set and clear it at once', () async {
      final categoryId = await createExpenseCategory();
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        categoryId: categoryId,
        occurredAt: base,
      );

      final cleared = await service.updateTransaction(
        transaction.id,
        clearCategory: true,
      );
      expect(cleared.categoryId, isNull);

      await expectLater(
        service.updateTransaction(
          transaction.id,
          categoryId: categoryId,
          clearCategory: true,
        ),
        throwsFinance(FinanceErrorCode.conflictingArguments),
      );
    });

    test('can clear the note with an empty string', () async {
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        note: 'Lunch',
        occurredAt: base,
      );

      final updated = await service.updateTransaction(transaction.id, note: '');

      expect(updated.note, '');
    });

    test('rejects a missing or deleted transaction', () async {
      await expectLater(
        service.updateTransaction('missing', amountMinor: 1),
        throwsFinance(FinanceErrorCode.transactionNotFound),
      );

      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: base,
      );
      await service.deleteTransaction(transaction.id);
      await expectLater(
        service.updateTransaction(transaction.id, amountMinor: 1),
        throwsFinance(FinanceErrorCode.transactionNotFound),
      );
    });

    test('rejects invalid fields', () async {
      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: base,
      );

      await expectLater(
        service.updateTransaction(transaction.id, amountMinor: 0),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
      await expectLater(
        service.updateTransaction(transaction.id, currency: 'usd'),
        throwsFinance(FinanceErrorCode.invalidCurrency),
      );
      await expectLater(
        service.updateTransaction(transaction.id, kind: 'transfer'),
        throwsFinance(FinanceErrorCode.invalidTransactionKind),
      );
      await expectLater(
        service.updateTransaction(transaction.id, categoryId: 'missing'),
        throwsFinance(FinanceErrorCode.categoryNotFound),
      );
    });
  });

  group('soft delete and restore', () {
    test(
      'deleting removes the row from the summary and restoring returns it',
      () async {
        final transaction = await service.createTransaction(
          kind: 'expense',
          amountMinor: 700,
          currency: 'USD',
          occurredAt: DateTime.utc(2026, 1, 15),
        );

        await service.deleteTransaction(transaction.id);
        expect(await service.getTransaction(transaction.id), isNull);
        var summary = await service.getMonthSummary(DateTime.utc(2026, 1));
        expect(summary.totalsFor('USD'), isNull);

        await service.restoreTransaction(transaction.id);
        expect(await service.getTransaction(transaction.id), isNotNull);
        summary = await service.getMonthSummary(DateTime.utc(2026, 1));
        expect(summary.totalsFor('USD')!.expenseMinor, 700);
      },
    );

    test('delete rejects a missing or already deleted transaction', () async {
      await expectLater(
        service.deleteTransaction('missing'),
        throwsFinance(FinanceErrorCode.transactionNotFound),
      );

      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: base,
      );
      await service.deleteTransaction(transaction.id);
      await expectLater(
        service.deleteTransaction(transaction.id),
        throwsFinance(FinanceErrorCode.transactionNotFound),
      );
    });

    test('restore rejects a missing or active transaction', () async {
      await expectLater(
        service.restoreTransaction('missing'),
        throwsFinance(FinanceErrorCode.transactionNotFound),
      );

      final transaction = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: base,
      );
      await expectLater(
        service.restoreTransaction(transaction.id),
        throwsFinance(FinanceErrorCode.transactionNotFound),
      );
    });
  });

  group('listTransactions', () {
    test('reads a half-open range newest first', () async {
      for (final day in [10, 15, 20]) {
        await service.createTransaction(
          kind: 'expense',
          amountMinor: day,
          currency: 'USD',
          occurredAt: DateTime.utc(2026, 1, day),
        );
      }

      final listed = await service.listTransactions(
        from: DateTime.utc(2026, 1, 10),
        to: DateTime.utc(2026, 1, 20),
      );

      expect(listed.map((transaction) => transaction.amountMinor), [15, 10]);
    });

    test('applies a bounded limit', () async {
      for (var i = 0; i < 5; i++) {
        await service.createTransaction(
          kind: 'expense',
          amountMinor: i + 1,
          currency: 'USD',
          occurredAt: DateTime.utc(2026, 1, 10 + i),
        );
      }

      expect(
        await service.listTransactions(
          from: DateTime.utc(2026, 1, 1),
          to: DateTime.utc(2026, 2, 1),
          limit: 2,
        ),
        hasLength(2),
      );
      expect(await service.listTransactions(), hasLength(5));
    });

    test('requires both range bounds together', () async {
      await expectLater(
        service.listTransactions(from: DateTime.utc(2026, 1, 1)),
        throwsFinance(FinanceErrorCode.invalidDateRange),
      );
      await expectLater(
        service.listTransactions(to: DateTime.utc(2026, 1, 1)),
        throwsFinance(FinanceErrorCode.invalidDateRange),
      );
    });

    test('rejects an empty or reversed range', () async {
      final at = DateTime.utc(2026, 1, 1);
      await expectLater(
        service.listTransactions(from: at, to: at),
        throwsFinance(FinanceErrorCode.invalidDateRange),
      );
      await expectLater(
        service.listTransactions(from: at.add(const Duration(days: 1)), to: at),
        throwsFinance(FinanceErrorCode.invalidDateRange),
      );
    });

    test('validates the limit', () async {
      await expectLater(
        service.listTransactions(limit: 0),
        throwsFinance(FinanceErrorCode.invalidLimit),
      );
      await expectLater(
        service.listTransactions(limit: FinanceService.maxLimit + 1),
        throwsFinance(FinanceErrorCode.invalidLimit),
      );
    });
  });

  group('amount and note bounds', () {
    test('rejects an amount above the supported maximum', () async {
      await expectLater(
        service.createTransaction(
          kind: 'expense',
          amountMinor: FinanceService.maxAmountMinor + 1,
          currency: 'USD',
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
      final created = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: base,
      );
      await expectLater(
        service.updateTransaction(
          created.id,
          amountMinor: FinanceService.maxAmountMinor + 1,
        ),
        throwsFinance(FinanceErrorCode.invalidAmount),
      );
    });

    test('accepts an amount of exactly the maximum', () async {
      final created = await service.createTransaction(
        kind: 'income',
        amountMinor: FinanceService.maxAmountMinor,
        currency: 'USD',
        occurredAt: base,
      );

      expect(created.amountMinor, FinanceService.maxAmountMinor);
    });

    test('rejects a note longer than the maximum', () async {
      final tooLong = 'a' * (FinanceService.maxNoteLength + 1);
      await expectLater(
        service.createTransaction(
          kind: 'expense',
          amountMinor: 100,
          currency: 'USD',
          note: tooLong,
          occurredAt: base,
        ),
        throwsFinance(FinanceErrorCode.invalidNote),
      );
      final created = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: base,
      );
      await expectLater(
        service.updateTransaction(created.id, note: tooLong),
        throwsFinance(FinanceErrorCode.invalidNote),
      );
    });

    test('accepts a note of exactly the maximum length', () async {
      final created = await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        note: 'a' * FinanceService.maxNoteLength,
        occurredAt: base,
      );

      expect(created.note, hasLength(FinanceService.maxNoteLength));
    });
  });

  group('listTransactions range bounds', () {
    test('treats non-midnight bounds as their calendar dates', () async {
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 100,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 5),
      );
      await service.createTransaction(
        kind: 'expense',
        amountMinor: 200,
        currency: 'USD',
        occurredAt: DateTime.utc(2026, 1, 6),
      );

      final rows = await service.listTransactions(
        from: DateTime.utc(2026, 1, 5, 18, 30),
        to: DateTime.utc(2026, 1, 6, 9, 15),
      );

      expect(rows.map((row) => row.amountMinor), [100]);
    });
  });
}
