import 'package:flutter_test/flutter_test.dart';

import 'finance_service_test_context.dart';

void main() {
  setUp(setUpFinanceService);
  tearDown(() => database.close());

  Future<void> expense(int amount, String note, int day, {String? category}) =>
      service.createTransaction(
        kind: 'expense',
        amountMinor: amount,
        currency: 'PHP',
        note: note,
        categoryId: category,
        occurredAt: DateTime(2026, 1, day),
      );

  setUp(() async {
    final food = await service.createCategory(name: 'Food', kind: 'expense');
    // The test clock says 15 January 2026.
    await expense(300, 'zebra snack', 14, category: food.id);
    await expense(300, 'bus', 10);
    await expense(150050, 'Rent', 15);
  });

  for (final (words, notes, isCertain) in [
    ('zebra snack', ['zebra snack'], true),
    ('my Zebra Snacks expense', ['zebra snack'], true),
    ('food', ['zebra snack'], true),
    ('3 pesos yesterday', ['zebra snack'], true),
    ('₱3.00', ['zebra snack', 'bus'], true),
    ('1,500.50', ['Rent'], true),
    ('2026-01-10', ['bus'], true),
    ('today', ['Rent'], true),
    ('zebra lunch', ['zebra snack'], false),
    ('coffee', <String>[], false),
    ('my last expense', ['Rent', 'zebra snack', 'bus'], false),
  ]) {
    test('"$words" finds $notes', () async {
      final found = await service.findTransactions(words);
      expect([for (final item in found.items) item.note], notes);
      expect(found.isCertain, isCertain);
    });
  }

  test(
    'an id finds that transaction, and a deleted one is not found',
    () async {
      final bus = (await service.findTransactions('bus')).items.single;
      expect((await service.findTransactions(bus.id)).items.single.id, bus.id);
      await service.deleteTransaction(bus.id);
      expect((await service.findTransactions('bus')).items, isEmpty);
    },
  );
}
