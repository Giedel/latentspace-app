import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/money.dart';

void main() {
  group('equality', () {
    test('equal when minor units and currency match', () {
      final a = Money(minorUnits: 1234, currency: 'USD');
      final b = Money(minorUnits: 1234, currency: 'USD');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect({a, b}, hasLength(1));
    });

    test('different when the currency differs', () {
      expect(
        Money(minorUnits: 1234, currency: 'USD'),
        isNot(Money(minorUnits: 1234, currency: 'EUR')),
      );
    });

    test('different when the minor units differ', () {
      expect(
        Money(minorUnits: 1234, currency: 'USD'),
        isNot(Money(minorUnits: 1235, currency: 'USD')),
      );
    });

    test('rejects a malformed currency code', () {
      expect(() => Money(minorUnits: 0, currency: 'usd'), throwsArgumentError);
      expect(() => Money(minorUnits: 0, currency: 'US'), throwsArgumentError);
    });
  });

  group('integer arithmetic', () {
    test('adds minor units exactly', () {
      expect(
        Money(minorUnits: 10, currency: 'USD') +
            Money(minorUnits: 20, currency: 'USD'),
        Money(minorUnits: 30, currency: 'USD'),
      );
    });

    test('subtracts minor units exactly and may go negative', () {
      expect(
        Money(minorUnits: 100, currency: 'USD') -
            Money(minorUnits: 250, currency: 'USD'),
        Money(minorUnits: -150, currency: 'USD'),
      );
    });

    test('refuses to mix currencies', () {
      expect(
        () =>
            Money(minorUnits: 1, currency: 'USD') +
            Money(minorUnits: 1, currency: 'EUR'),
        throwsArgumentError,
      );
      expect(
        () =>
            Money(minorUnits: 1, currency: 'USD') -
            Money(minorUnits: 1, currency: 'EUR'),
        throwsArgumentError,
      );
    });

    test('reports zero and sign', () {
      expect(Money(minorUnits: 0, currency: 'USD').isZero, isTrue);
      expect(Money(minorUnits: 0, currency: 'USD').isNegative, isFalse);
      expect(Money(minorUnits: -1, currency: 'USD').isNegative, isTrue);
    });
  });

  group('formatting', () {
    String format(Money money, [String locale = 'en']) =>
        money.format(locale: locale);

    test('uses the currency symbol and two decimals', () {
      expect(format(Money(minorUnits: 123456, currency: 'USD')), r'$1,234.56');
      expect(format(Money(minorUnits: 100, currency: 'EUR')), '€1.00');
      expect(format(Money(minorUnits: 5, currency: 'GBP')), '£0.05');
    });

    test('uses zero decimals for currencies without minor units', () {
      expect(Money.decimalDigitsFor('JPY'), 0);
      expect(format(Money(minorUnits: 1234, currency: 'JPY')), '¥1,234');
    });

    test('uses three decimals for currencies with a thousandth', () {
      expect(Money.decimalDigitsFor('KWD'), 3);
      expect(
        format(Money(minorUnits: 1234567, currency: 'KWD')),
        'د.ك1,234.567',
      );
    });

    test('formats negative amounts with a leading sign', () {
      expect(format(Money(minorUnits: -100, currency: 'USD')), r'-$1.00');
    });

    test('formats zero', () {
      expect(format(Money(minorUnits: 0, currency: 'USD')), r'$0.00');
    });

    test('follows the grouping and decimal separator of the locale', () {
      expect(
        format(Money(minorUnits: 123456, currency: 'USD'), 'de'),
        r'$1.234,56',
      );
    });

    test('falls back to the code for an unknown but well-formed currency', () {
      expect(format(Money(minorUnits: 100, currency: 'XYZ')), 'XYZ 1.00');
    });

    test('never uses floating point for the minor units', () {
      expect(format(Money(minorUnits: 1, currency: 'USD')), r'$0.01');
      expect(format(Money(minorUnits: 101, currency: 'USD')), r'$1.01');
    });
  });

  group('parsing', () {
    Money moneyOf(MoneyParseResult result) => switch (result) {
      MoneyParsed(:final money) => money,
      MoneyParseFailed(:final error) => throw StateError(
        'parse failed: $error',
      ),
    };

    MoneyParseError errorOf(MoneyParseResult result) => switch (result) {
      MoneyParsed(:final money) => throw StateError('parsed: $money'),
      MoneyParseFailed(:final error) => error,
    };

    test('parses a plain amount', () {
      expect(
        moneyOf(Money.parse('1234.56', currency: 'USD')),
        Money(minorUnits: 123456, currency: 'USD'),
      );
    });

    test('parses grouping commas', () {
      expect(
        moneyOf(Money.parse('1,234.56', currency: 'USD')),
        Money(minorUnits: 123456, currency: 'USD'),
      );
    });

    test('pads a missing or short fraction', () {
      expect(
        moneyOf(Money.parse('12', currency: 'USD')),
        Money(minorUnits: 1200, currency: 'USD'),
      );
      expect(
        moneyOf(Money.parse('12.3', currency: 'USD')),
        Money(minorUnits: 1230, currency: 'USD'),
      );
      expect(
        moneyOf(Money.parse('.5', currency: 'USD')),
        Money(minorUnits: 50, currency: 'USD'),
      );
    });

    test('trims surrounding whitespace and accepts a leading plus', () {
      expect(
        moneyOf(Money.parse('  +42.00 ', currency: 'USD')),
        Money(minorUnits: 4200, currency: 'USD'),
      );
    });

    test('parses zero', () {
      expect(
        moneyOf(Money.parse('0.00', currency: 'USD')),
        Money(minorUnits: 0, currency: 'USD'),
      );
    });

    test('parses native currency precision', () {
      expect(
        moneyOf(Money.parse('1234', currency: 'JPY')),
        Money(minorUnits: 1234, currency: 'JPY'),
      );
      expect(
        moneyOf(Money.parse('1.234', currency: 'KWD')),
        Money(minorUnits: 1234, currency: 'KWD'),
      );
    });

    test('accepts a negative amount only when allowed', () {
      expect(
        moneyOf(Money.parse('-12.00', currency: 'USD', allowNegative: true)),
        Money(minorUnits: -1200, currency: 'USD'),
      );
      expect(
        errorOf(Money.parse('-12.00', currency: 'USD')),
        MoneyParseError.negativeNotAllowed,
      );
    });

    test('rejects empty input', () {
      expect(errorOf(Money.parse('', currency: 'USD')), MoneyParseError.empty);
      expect(
        errorOf(Money.parse('   ', currency: 'USD')),
        MoneyParseError.empty,
      );
    });

    test('rejects malformed input', () {
      for (final text in [
        'abc',
        '12.',
        '.',
        '-',
        '1 234',
        '1,23.00',
        '12,34',
        '12.3.4',
        '1.2,3',
      ]) {
        expect(
          errorOf(Money.parse(text, currency: 'USD')),
          MoneyParseError.invalidCharacters,
          reason: text,
        );
      }
    });

    test('rejects more decimals than the currency allows', () {
      expect(
        errorOf(Money.parse('1.234', currency: 'USD')),
        MoneyParseError.tooManyDecimals,
      );
      expect(
        errorOf(Money.parse('1.5', currency: 'JPY')),
        MoneyParseError.tooManyDecimals,
      );
    });

    test('rejects a value that does not fit in an integer', () {
      expect(
        errorOf(Money.parse('99999999999999999999', currency: 'USD')),
        MoneyParseError.outOfRange,
      );
    });

    test('rejects a malformed currency without throwing', () {
      expect(
        errorOf(Money.parse('1.00', currency: 'usd')),
        MoneyParseError.invalidCurrency,
      );
    });
  });
}
