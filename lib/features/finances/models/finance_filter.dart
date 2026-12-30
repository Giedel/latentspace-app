import '../../../core/database/app_database.dart';
import '../../../core/finance/finance_insights.dart';

/// One part of the spending chart: a category, or several small ones.
class SpendingSlice {
  const SpendingSlice({
    required this.label,
    required this.currency,
    required this.expenseMinor,
    required this.percent,
    required this.categoryIds,
    required this.colorIndex,
  });

  final String label;
  final String currency;
  final int expenseMinor;
  final int percent;

  /// Null stands for spending without an active category.
  final Set<String?> categoryIds;

  /// The chart colour, or null for the neutral one.
  final int? colorIndex;

  /// The most categories with a colour of their own.
  static const maxColored = 5;

  /// The parts of one currency's spending, largest first and the neutral one
  /// last.
  ///
  /// A category gets its colour from its place among [categories] by age, not
  /// from how much was spent, so it keeps it from month to month unless two
  /// shown categories want the same one.
  static List<SpendingSlice> of(
    CurrencyInsights insights,
    List<FinanceCategory> categories,
  ) {
    final byAge = [...categories]
      ..sort((a, b) {
        final byCreation = a.createdAt.compareTo(b.createdAt);
        return byCreation != 0 ? byCreation : a.id.compareTo(b.id);
      });
    final age = {for (final (i, category) in byAge.indexed) category.id: i};
    final named = [
      for (final share in insights.shares)
        if (share.categoryId != null) share,
    ];
    final colored = named.take(maxColored).toList();
    final rest = [
      ...named.skip(maxColored),
      for (final share in insights.shares)
        if (share.categoryId == null) share,
    ];

    final colorOf = <String?, int>{};
    final free = [for (var i = 0; i < maxColored; i++) i];
    final oldestFirst = [...colored]
      ..sort(
        (a, b) => (age[a.categoryId] ?? 0).compareTo(age[b.categoryId] ?? 0),
      );
    for (final share in oldestFirst) {
      final wanted = (age[share.categoryId] ?? 0) % maxColored;
      final index = free.contains(wanted) ? wanted : free.first;
      free.remove(index);
      colorOf[share.categoryId] = index;
    }

    return [
      for (final share in colored)
        SpendingSlice(
          label: share.categoryName ?? 'Uncategorized',
          currency: insights.currency,
          expenseMinor: share.expenseMinor,
          percent: share.percent,
          categoryIds: {share.categoryId},
          colorIndex: colorOf[share.categoryId],
        ),
      if (rest.isNotEmpty)
        SpendingSlice(
          // There is a category with the name "Other".
          label: named.length > maxColored
              ? 'Everything else'
              : 'Uncategorized',
          currency: insights.currency,
          expenseMinor: rest.fold(0, (sum, share) => sum + share.expenseMinor),
          percent: rest.fold(0, (sum, share) => sum + share.percent),
          categoryIds: {for (final share in rest) share.categoryId},
          colorIndex: null,
        ),
    ];
  }

  bool isSameAs(SpendingSlice? other) =>
      other != null &&
      other.currency == currency &&
      other.categoryIds.length == categoryIds.length &&
      other.categoryIds.containsAll(categoryIds);
}

/// What narrows the list of transactions.
class FinanceFilter {
  const FinanceFilter({this.kind, this.query = '', this.slice});

  /// `expense`, `income`, or null for both.
  final String? kind;
  final String query;
  final SpendingSlice? slice;

  bool get isActive => kind != null || slice != null || query.trim().isNotEmpty;

  /// The matching [transactions], in their order.
  List<FinanceTransaction> apply(
    List<FinanceTransaction> transactions,
    List<FinanceCategory> categories,
  ) {
    if (!isActive) return transactions;
    final names = {
      for (final category in categories) category.id: category.name,
    };
    final words = query.trim().toLowerCase();
    final slice = this.slice;
    return [
      for (final transaction in transactions)
        if ((kind == null || transaction.kind == kind) &&
            (slice == null ||
                transaction.kind == 'expense' &&
                    transaction.currency == slice.currency &&
                    slice.categoryIds.contains(
                      names.containsKey(transaction.categoryId)
                          ? transaction.categoryId
                          : null,
                    )) &&
            (words.isEmpty ||
                transaction.note.toLowerCase().contains(words) ||
                (names[transaction.categoryId]?.toLowerCase().contains(words) ??
                    false)))
          transaction,
    ];
  }
}
