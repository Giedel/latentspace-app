import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/exchange_rate_service.dart';

void main() {
  group('ExchangeRatesSnapshot', () {
    final snapshot = ExchangeRatesSnapshot(
      baseCurrency: 'USD',
      updatedAtUtc: DateTime.utc(2026, 12, 31, 4, 0),
      rates: const {
        'USD': 1.0,
        'EUR': 0.9,
        'PHP': 56.0,
        'JPY': 150.0,
      },
    );

    test('returns minorUnits unchanged for same currency', () {
      expect(
        snapshot.convertMinorUnits(
          minorUnits: 1234,
          fromCurrency: 'USD',
          toCurrency: 'USD',
        ),
        1234,
      );
    });

    test('converts between two decimal currencies', () {
      expect(
        snapshot.convertMinorUnits(
          minorUnits: 1000, // $10.00
          fromCurrency: 'USD',
          toCurrency: 'PHP',
        ),
        56000, // ₱560.00
      );
      expect(
        snapshot.convertMinorUnits(
          minorUnits: 900, // €9.00
          fromCurrency: 'EUR',
          toCurrency: 'USD',
        ),
        1000, // $10.00
      );
    });

    test('adjusts for zero-decimal currencies like JPY', () {
      expect(
        snapshot.convertMinorUnits(
          minorUnits: 1000, // $10.00
          fromCurrency: 'USD',
          toCurrency: 'JPY',
        ),
        1500, // ¥1,500
      );
      expect(
        snapshot.convertMinorUnits(
          minorUnits: 1500, // ¥1,500
          fromCurrency: 'JPY',
          toCurrency: 'USD',
        ),
        1000, // $10.00
      );
    });

    test('returns null when rate is missing instead of inventing one', () {
      expect(
        snapshot.convertMinorUnits(
          minorUnits: 500,
          fromCurrency: 'USD',
          toCurrency: 'ZZZ',
        ),
        isNull,
      );
    });

    test('round-trips through JSON cache string', () {
      final restored = ExchangeRatesSnapshot.fromJsonString(
        snapshot.toJsonString(),
      );
      expect(restored, isNotNull);
      expect(restored!.baseCurrency, 'USD');
      expect(restored.rates['PHP'], 56.0);
      expect(restored.updatedAtUtc, snapshot.updatedAtUtc);
    });
  });
}
