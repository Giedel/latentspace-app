import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_summary.dart';
import 'package:latentspace/core/finance/money.dart';
import 'package:latentspace/features/finances/utils/finance_display.dart';

void main() {
  group('financeMonthRange', () {
    test('is the half-open UTC range of the month', () {
      final (from, to) = financeMonthRange(DateTime(2026, 12, 22, 10));
      expect(from, DateTime.utc(2026, 12, 1));
      expect(to, DateTime.utc(2027, 1, 1));
    });
  });

  group('financeDayLabel', () {
    final now = DateTime(2026, 12, 22, 10);

    test('names near days', () {
      expect(financeDayLabel(DateTime(2026, 12, 22), now: now), 'Today');
      expect(financeDayLabel(DateTime(2026, 12, 21), now: now), 'Yesterday');
      expect(financeDayLabel(DateTime(2026, 12, 23), now: now), 'Tomorrow');
    });

    test('uses weekday, day and month for other days', () {
      expect(financeDayLabel(DateTime(2026, 12, 5), now: now), 'Sat 5 Dec');
      expect(financeDayLabel(DateTime(2027, 1, 5), now: now), 'Tue 5 Jan 2027');
    });
  });

  group('financePlainAmount', () {
    test('writes the amount without symbol or grouping', () {
      expect(financePlainAmount(123456, 'USD'), '1234.56');
      expect(financePlainAmount(5, 'USD'), '0.05');
      expect(financePlainAmount(500, 'JPY'), '500');
      expect(financePlainAmount(1234, 'KWD'), '1.234');
    });
  });

  group('financeAmountError', () {
    test('accepts a valid positive amount', () {
      expect(financeAmountError('12.34', currency: 'USD'), isNull);
    });

    test('rejects empty, malformed and zero amounts', () {
      expect(financeAmountError('', currency: 'USD'), 'Enter an amount.');
      expect(
        financeAmountError('12a', currency: 'USD'),
        'Use digits only, for example 12.34.',
      );
      expect(
        financeAmountError('0', currency: 'USD'),
        'Enter an amount above zero.',
      );
      expect(
        financeAmountError('1.234', currency: 'USD'),
        'That amount has too many decimals for the currency.',
      );
    });

    test('allows zero when the form permits it', () {
      expect(financeAmountError('0', currency: 'USD', allowZero: true), isNull);
    });
  });

  group('budget labels', () {
    BudgetProgress progress({required int limit, required int spent}) {
      return BudgetProgress(
        budgetId: 'budget-1',
        categoryId: 'category-1',
        categoryName: 'Groceries',
        currency: 'USD',
        limitMinor: limit,
        spentMinor: spent,
      );
    }

    test('shows the remaining amount and percentage', () {
      final item = progress(limit: 50000, spent: 12345);
      expect(financeBudgetRemainingLabel(item), r'$376.55 left');
      expect(financeBudgetPercentLabel(item), '24%');
      expect(financeBudgetProgressValue(item), closeTo(0.24, 0.001));
    });

    test('shows an over-budget amount and clamps the bar', () {
      final item = progress(limit: 10000, spent: 12000);
      expect(financeBudgetRemainingLabel(item), r'$20.00 over');
      expect(financeBudgetPercentLabel(item), 'Over');
      expect(financeBudgetProgressValue(item), 1);
    });

    test('says there is no limit for a zero budget', () {
      final item = progress(limit: 0, spent: 0);
      expect(financeBudgetPercentLabel(item), 'No limit');
      expect(financeBudgetProgressValue(item), 0);
    });
  });

  group('financeSignedAmount', () {
    test('marks income and expense with a sign', () {
      expect(
        financeSignedAmount(kind: 'income', amountMinor: 1234, currency: 'USD'),
        '+\$12.34',
      );
      expect(
        financeSignedAmount(
          kind: 'expense',
          amountMinor: 1234,
          currency: 'USD',
        ),
        '−\$12.34',
      );
    });
  });

  group('financeErrorMessage', () {
    test('passes through safe finance messages and hides raw errors', () {
      expect(financeErrorMessage(StateError('raw'), 'Safe.'), 'Safe.');
    });
  });

  group('Money formatting baseline', () {
    test('formats grouped majors with the currency symbol', () {
      expect(Money(minorUnits: 250000, currency: 'USD').format(), r'$2,500.00');
    });
  });
}
