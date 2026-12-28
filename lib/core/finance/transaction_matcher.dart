import '../database/app_database.dart';
import 'money.dart';

/// Transactions that fit the words someone used, best first.
///
/// [isCertain] is false when some of the words fit nothing, so the caller must
/// ask before acting on the result.
typedef TransactionMatches = ({List<FinanceTransaction> items, bool isCertain});

/// Finds transactions by note, category, amount, or date.
abstract final class TransactionMatcher {
  /// Words that say nothing about which transaction is meant.
  static const _filler = {
    ...{'a', 'an', 'the', 'my', 'that', 'this', 'one', 'it', 'on', 'for'},
    ...{'of', 'from', 'in', 'at', 'and', 'with', 'i', 'spent', 'paid'},
    ...{'expense', 'expenses', 'income', 'transaction', 'transactions'},
    ...{
      'last',
      'latest',
      'newest',
      'recent',
      'entry',
      'payment',
      'purchase',
      'cost',
      'record',
    },
    ...{'peso', 'pesos', 'php', 'dollar', 'dollars', 'usd', 'euro', 'euros'},
  };

  static final _token = RegExp(
    r'\d{4}-\d{2}-\d{2}|\d+(?:\.\d+)?|[\p{L}\p{M}]+',
    unicode: true,
  );

  static TransactionMatches find(
    List<FinanceTransaction> transactions,
    String words, {
    required Map<String, String> categoryNames,
    required DateTime today,
  }) {
    final wanted = _tokens(words).difference(_filler);
    if (wanted.isEmpty) return (items: transactions, isCertain: false);

    var best = 0;
    var items = <FinanceTransaction>[];
    for (final transaction in transactions) {
      final facts = {
        ..._tokens(transaction.note),
        ..._tokens(categoryNames[transaction.categoryId] ?? ''),
        ..._dateWords(transaction.occurredAt, today),
      };
      final score = wanted
          .where((word) => _fits(word, facts, transaction))
          .length;
      if (score == 0 || score < best) continue;
      if (score > best) items = [];
      best = score;
      items.add(transaction);
    }
    return (items: items, isCertain: best == wanted.length);
  }

  static Set<String> _tokens(String text) {
    final plain = text
        .toLowerCase()
        .replaceAll(RegExp(r"['’]s\b"), '')
        .replaceAllMapped(RegExp(r'(\d),(?=\d{3})'), (match) => match[1]!);
    return {for (final match in _token.allMatches(plain)) match[0]!};
  }

  static bool _fits(String word, Set<String> facts, FinanceTransaction item) {
    if (facts.contains(word)) return true;
    if (Money.parse(word, currency: item.currency) case MoneyParsed(
      :final money,
    )) {
      return money.minorUnits == item.amountMinor;
    }
    // "snacks" and "snack" are the same thing to the person asking.
    return word.length > 3 &&
        facts.any((fact) => fact == '${word}s' || '${fact}s' == word);
  }

  static Set<String> _dateWords(DateTime day, DateTime today) {
    final age = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
    return {
      day.toIso8601String().substring(0, 10),
      if (age == 0) 'today',
      if (age == 1) 'yesterday',
    };
  }
}
