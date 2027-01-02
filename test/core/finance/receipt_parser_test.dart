import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/finance/finance_service.dart';
import 'package:latentspace/core/finance/receipt_parser.dart';

void main() {
  group('ReceiptParser', () {
    test('returns empty fields for blank input', () {
      final parsed = ReceiptParser.parse('   \n\n  ');
      expect(parsed.amountText, isNull);
      expect(parsed.currency, isNull);
      expect(parsed.date, isNull);
      expect(parsed.merchant, isNull);
    });

    test('parses Philippine receipt preferring TOTAL over SUBTOTAL and CHANGE', () {
      const text = '''
COFFEE PROJECT
Official Receipt
Date: 2027-01-02
Latte                  180.00
Croissant              120.00
SUBTOTAL               300.00
VAT                     36.00
TOTAL                 ₱336.00
CASH                   500.00
CHANGE                 164.00
''';
      final parsed = ReceiptParser.parse(text);
      expect(parsed.merchant, 'COFFEE PROJECT');
      expect(parsed.amountText, '336.00');
      expect(parsed.currency, 'PHP');
      expect(parsed.date, DateTime(2027, 1, 2));
    });

    test('parses US receipt with named month and comma thousands', () {
      const text = '''
BLUE BOTTLE CAFE
Jan 15, 2026
Order #42
Amount Due: \$1,245.50
''';
      final parsed = ReceiptParser.parse(text);
      expect(parsed.merchant, 'BLUE BOTTLE CAFE');
      expect(parsed.amountText, '1245.50');
      expect(parsed.currency, 'USD');
      expect(parsed.date, DateTime(2026, 1, 15));
    });

    test('parses European decimal comma format', () {
      const text = '''
Boulangerie Lyon
18/05/2026
TOTAL EUR 1.234,56
''';
      final parsed = ReceiptParser.parse(text);
      expect(parsed.merchant, 'Boulangerie Lyon');
      expect(parsed.amountText, '1234.56');
      expect(parsed.currency, 'EUR');
      expect(parsed.date, DateTime(2026, 5, 18));
    });

    test('falls back to largest non-ignored amount when no TOTAL label exists', () {
      const text = '''
Corner Mart
Coffee 4.50
Sandwich 12.75
Tax 1.50
Cash 20.00
''';
      final parsed = ReceiptParser.parse(text);
      expect(parsed.amountText, '12.75');
    });

    test('ignores invalid calendar dates', () {
      const text = '''
Test Store
2026-02-31
TOTAL 10.00
''';
      final parsed = ReceiptParser.parse(text);
      expect(parsed.date, isNull);
      expect(parsed.amountText, '10.00');
    });

    test('truncates overly long merchant header to maxNoteLength', () {
      final longName = 'A' * (FinanceService.maxNoteLength + 50);
      final parsed = ReceiptParser.parse('$longName\nTOTAL 5.00');
      expect(parsed.merchant, isNotNull);
      expect(parsed.merchant!.length, lessThanOrEqualTo(FinanceService.maxNoteLength));
    });
  });
}
