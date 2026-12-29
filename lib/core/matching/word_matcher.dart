/// Items that fit the words someone used.
///
/// [isCertain] is false when some of the words fit nothing, so the caller must
/// ask before acting on the result.
typedef WordMatches<T> = ({List<T> items, bool isCertain});

/// Finds stored items by the words a person uses for them.
abstract final class WordMatcher {
  /// Words that never say which item is meant.
  static const _filler = {
    ...{'a', 'an', 'the', 'my', 'that', 'this', 'one', 'it', 'on', 'for'},
    ...{'of', 'from', 'in', 'at', 'to', 'and', 'with', 'i', 'called'},
    ...{'titled', 'named', 'last', 'latest', 'newest', 'recent'},
  };

  /// What to do with an item, such as "mark pay rent as done". Like the words
  /// for its kind, they only help to choose between items.
  static const _commands = {
    ...{'mark', 'as', 'done', 'complete', 'completed', 'finished', 'delete'},
    ...{'remove', 'cancel', 'move', 'change', 'rename', 'update'},
  };

  static final _token = RegExp(
    r'\d{4}-\d{2}-\d{2}|\d+(?:\.\d+)?|[\p{L}\p{M}]+',
    unicode: true,
  );

  /// Returns the items that fit the most of [words].
  ///
  /// [kindWords] name the kind of item, such as "event". They only help to
  /// choose between items, because they are rarely part of the title.
  /// [alsoFits] accepts words that are not in [textOf], such as an amount.
  static WordMatches<T> find<T>(
    List<T> items,
    String words, {
    required String Function(T item) textOf,
    required DateTime today,
    DateTime? Function(T item)? dayOf,
    Set<String> kindWords = const {},
    bool Function(String word, T item)? alsoFits,
  }) {
    final given = _tokens(words).difference(_filler);
    final hints = {...kindWords, ..._commands};
    final required = given.difference(hints);
    final kinds = given.intersection(hints);

    var best = (required: 0, kinds: 0);
    var found = <T>[];
    for (final item in items) {
      final facts = {
        ..._tokens(textOf(item)),
        if (dayOf?.call(item) case final day?) ..._dayWords(day, today),
      };
      int count(Set<String> wanted) => wanted
          .where(
            (word) =>
                _isIn(word, facts) || (alsoFits?.call(word, item) ?? false),
          )
          .length;
      final score = (required: count(required), kinds: count(kinds));
      if (score.required + score.kinds == 0 || _isLess(score, best)) continue;
      if (_isLess(best, score)) found = [];
      best = score;
      found.add(item);
    }
    // Without a word that tells items apart, every item is possible.
    if (required.isEmpty && best.kinds == 0) {
      return (items: items, isCertain: false);
    }
    if (required.isNotEmpty && best.required == 0) {
      return (items: <T>[], isCertain: false);
    }
    return (items: found, isCertain: best.required == required.length);
  }

  static bool _isLess(
    ({int required, int kinds}) a,
    ({int required, int kinds}) b,
  ) => a.required < b.required || a.required == b.required && a.kinds < b.kinds;

  static Set<String> _tokens(String text) {
    final plain = text
        .toLowerCase()
        .replaceAll(RegExp(r"['’]s\b"), '')
        .replaceAllMapped(RegExp(r'(\d),(?=\d{3})'), (match) => match[1]!);
    return {for (final match in _token.allMatches(plain)) match[0]!};
  }

  static bool _isIn(String word, Set<String> facts) =>
      facts.contains(word) ||
      // "snacks" and "snack" are the same thing to the person asking.
      word.length > 3 &&
          facts.any((fact) => fact == '${word}s' || '${fact}s' == word);

  static Set<String> _dayWords(DateTime day, DateTime today) {
    const weekdays = [
      ...['monday', 'tuesday', 'wednesday', 'thursday', 'friday'],
      ...['saturday', 'sunday'],
    ];
    final offset = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    return {
      day.toIso8601String().substring(0, 10),
      if (offset == 0) 'today',
      if (offset == -1) 'yesterday',
      if (offset == 1) 'tomorrow',
      if (offset.abs() < 7) weekdays[day.weekday - 1],
    };
  }
}
