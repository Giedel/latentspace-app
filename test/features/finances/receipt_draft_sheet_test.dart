import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/finances/models/receipt_draft.dart';
import 'package:latentspace/features/finances/widgets/finance_transaction_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  testWidgets('FinanceTransactionSheet pre-fills fields from ReceiptDraft', (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: FinanceTransactionSheet(
              categories: const [],
              defaultCurrency: 'USD',
              now: DateTime(2027, 1, 2),
              initialDraft: ReceiptDraft(
                amountText: '336.00',
                currency: 'PHP',
                date: DateTime(2027, 1, 1),
                note: 'COFFEE PROJECT',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('finance-receipt-banner')), findsOneWidget);
    final amountField = tester.widget<TextField>(
      find.byKey(const ValueKey('finance-amount-field')),
    );
    expect(amountField.controller?.text, '336.00');

    final currencyField = tester.widget<TextField>(
      find.byKey(const ValueKey('finance-currency-field')),
    );
    expect(currencyField.controller?.text, 'PHP');

    final noteField = tester.widget<TextField>(
      find.byKey(const ValueKey('finance-note-field')),
    );
    expect(noteField.controller?.text, 'COFFEE PROJECT');
  });
}
