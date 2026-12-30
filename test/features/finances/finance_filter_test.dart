import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/finance/finance_insights.dart';
import 'package:latentspace/features/finances/models/finance_filter.dart';
import 'package:latentspace/features/finances/utils/finance_display.dart';

final _day = DateTime.utc(2026, 5, 4);

FinanceCategory _category(int n) => FinanceCategory(
  id: 'c$n',
  name: 'Category $n',
  kind: 'expense',
  createdAt: _day.add(Duration(minutes: n)),
  updatedAt: _day,
);

SpendingShare _share(int? n, int percent) => SpendingShare(
  categoryId: n == null ? null : 'c$n',
  categoryName: n == null ? null : 'Category $n',
  expenseMinor: percent * 100,
  percent: percent,
);

CurrencyInsights _insights(List<SpendingShare> shares) => CurrencyInsights(
  currency: 'USD',
  months: const [],
  shares: shares,
  change: null,
  safeToSpend: null,
);

FinanceTransaction _transaction(
  String id, {
  String kind = 'expense',
  String currency = 'USD',
  String? categoryId,
  String note = '',
}) => FinanceTransaction(
  id: id,
  kind: kind,
  amountMinor: 100,
  currency: currency,
  categoryId: categoryId,
  note: note,
  occurredAt: _day,
  createdAt: _day,
  updatedAt: _day,
);

void main() {
  final categories = [for (var n = 0; n < 8; n++) _category(n)];

  group('SpendingSlice', () {
    test('a category keeps its colour when the ranking changes', () {
      int? colorOf(List<SpendingShare> shares, String label) =>
          SpendingSlice.of(
            _insights(shares),
            categories,
          ).singleWhere((slice) => slice.label == label).colorIndex;

      expect(colorOf([_share(2, 70), _share(0, 30)], 'Category 2'), 2);
      expect(colorOf([_share(0, 60), _share(2, 40)], 'Category 2'), 2);
    });

    test('small categories and uncategorized spending share a part', () {
      final slices = SpendingSlice.of(
        _insights([
          _share(0, 30),
          _share(null, 20),
          for (final (n, percent) in [
            (1, 15),
            (5, 12),
            (3, 10),
            (4, 8),
            (6, 5),
          ])
            _share(n, percent),
        ]),
        categories,
      );

      expect(slices, hasLength(6));
      expect(slices.last.label, 'Everything else');
      expect(slices.last.percent, 25);
      expect(slices.last.categoryIds, {'c6', null});
      expect(slices.last.colorIndex, isNull);
      expect(slices.fold(0, (sum, slice) => sum + slice.percent), 100);
      final colors = [for (final slice in slices.take(5)) slice.colorIndex];
      expect(colors.toSet(), hasLength(5));
    });

    test('uncategorized spending has its name when nothing else is small', () {
      final slices = SpendingSlice.of(
        _insights([_share(null, 60), _share(1, 40)]),
        categories,
      );
      expect(
        [for (final s in slices) s.label],
        ['Category 1', 'Uncategorized'],
      );
    });
  });

  group('FinanceFilter', () {
    final transactions = [
      _transaction('a', categoryId: 'c1', note: 'Train ticket'),
      _transaction('b', categoryId: 'gone'),
      _transaction('c', kind: 'income', categoryId: 'c1'),
      _transaction('d', currency: 'EUR', categoryId: 'c1'),
    ];
    List<String> ids(FinanceFilter filter) => [
      for (final item in filter.apply(transactions, categories)) item.id,
    ];
    SpendingSlice slice(Set<String?> ids) => SpendingSlice(
      label: '',
      currency: 'USD',
      expenseMinor: 1,
      percent: 100,
      categoryIds: ids,
      colorIndex: null,
    );

    test('matches kind, note and category name', () {
      expect(ids(const FinanceFilter()), ['a', 'b', 'c', 'd']);
      expect(ids(const FinanceFilter(kind: 'income')), ['c']);
      expect(ids(const FinanceFilter(query: ' TRAIN ')), ['a']);
      expect(ids(const FinanceFilter(query: 'category 1')), ['a', 'c', 'd']);
    });

    test('a slice is spending of its currency only', () {
      expect(ids(FinanceFilter(slice: slice({'c1'}))), ['a']);
    });

    test('a deleted category counts as uncategorized', () {
      expect(ids(FinanceFilter(slice: slice({null}))), ['b']);
    });
  });

  group('chart labels', () {
    test('the axis ends at a round number that is high enough', () {
      expect(financeAxisTop(0, 'USD'), 100);
      expect(financeAxisTop(100, 'USD'), 100);
      expect(financeAxisTop(101, 'USD'), 200);
      expect(financeAxisTop(210000, 'USD'), 250000);
      expect(financeAxisTop(320000, 'USD'), 500000);
      expect(financeAxisTop(2100, 'JPY'), 2500);
    });

    test('amounts are short', () {
      expect(financeCompactLabel(250000, 'USD'), r'$2.5K');
      expect(financeCompactLabel(500000, 'USD'), r'$5K');
      expect(financeCompactLabel(20000, 'USD'), r'$200');
      expect(financeCompactLabel(100000000000, 'USD'), r'$1B');
    });

    test('the change names the month before, also in January', () {
      String label(int percent, {bool sameDays = false, int month = 1}) =>
          financeChangeLabel(
            SpendingChange(
              previousMinor: 1,
              percent: percent,
              isSameDays: sameDays,
            ),
            DateTime(2026, month),
          );
      expect(label(-11), '11% less spent than in December');
      expect(
        label(4, sameDays: true, month: 12),
        '4% more spent than by this day in November',
      );
      expect(label(0), 'About as much spent as in December');
    });
  });
}
