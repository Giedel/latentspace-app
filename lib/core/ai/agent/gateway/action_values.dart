import '../../../finance/money.dart';

/// Translates between tool values and values a small model handles reliably.
///
/// Tools use integer minor units and UTC instants. On a device the model
/// misread both, so it sees decimal amounts and local times instead.
abstract final class ActionValues {
  static const _toolAmount = 'amount_minor';
  static const _modelAmount = 'amount';
  static const _minorSuffix = '_minor';
  static const _weekdays = [
    ...['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'],
    ...['Saturday', 'Sunday'],
  ];

  /// A tool schema as declared to the model.
  ///
  /// Length and range limits are left out: they cost tokens, and the
  /// application validates every call against the full schema anyway.
  static Map<String, Object?> schemaForModel(Map<String, Object?> schema) {
    final properties = schema['properties'];
    final required = schema['required'];
    return {
      'type': 'object',
      'properties': {
        if (properties is Map)
          for (final entry in properties.entries)
            if (entry.key == _toolAmount)
              _modelAmount: {'type': 'number', 'description': 'e.g. 12.50'}
            else if (entry.key == 'currency')
              'currency': {
                'type': 'string',
                'description': 'PHP for pesos, USD for dollars',
              }
            else
              '${entry.key}': _propertyForModel(entry.value as Map),
      },
      if (required is List)
        'required': [
          for (final key in required) key == _toolAmount ? _modelAmount : key,
        ],
    };
  }

  static Map<String, Object?> _propertyForModel(Map<Object?, Object?> spec) => {
    'type': spec['type'],
    if (spec['enum'] case final List<Object?> values) 'enum': values,
    if (spec['items'] case {'type': final Object type}) 'items': {'type': type},
  };

  /// Model arguments as the tool expects them, or a problem to report.
  static ({Map<String, Object?> arguments, String? problem}) argumentsForTool(
    Map<String, Object?> arguments,
    Map<String, Object?> schema,
  ) {
    final properties = schema['properties'];
    if (properties is! Map || !properties.containsKey(_toolAmount)) {
      return (arguments: arguments, problem: null);
    }
    // The declared name is `amount`; minor units from the model are a guess.
    if (arguments.containsKey(_toolAmount)) {
      return (arguments: arguments, problem: 'use amount, e.g. 12.50');
    }
    var amount = arguments[_modelAmount];
    if (amount == null) return (arguments: arguments, problem: null);
    // 500.0 is a whole amount, also in currencies without decimals.
    if (amount is double && amount == amount.truncateToDouble()) {
      amount = amount.toStringAsFixed(0);
    }

    final currency = arguments['currency'];
    final parsed = currency is String
        ? Money.parse('$amount'.trim(), currency: _currencyCode(currency))
        : const MoneyParseFailed(MoneyParseError.invalidCurrency);
    if (parsed is MoneyParsed) {
      return (
        arguments: {
          for (final entry in arguments.entries)
            if (entry.key == _modelAmount)
              _toolAmount: parsed.money.minorUnits
            else if (entry.key == 'currency')
              'currency': parsed.money.currency
            else
              entry.key: entry.value,
        },
        problem: null,
      );
    }
    return (
      arguments: arguments,
      problem: switch ((parsed as MoneyParseFailed).error) {
        MoneyParseError.invalidCurrency =>
          'amount needs currency as a three-letter code: PHP for pesos, USD '
              'for dollars, EUR for euros. Work it out yourself and call again',
        MoneyParseError.tooManyDecimals =>
          'amount has too many decimals for this currency',
        _ => 'amount must be a positive decimal number, e.g. 12.50',
      },
    );
  }

  static String _currencyCode(String value) => value.trim().toUpperCase();

  /// Validator messages with the names the model was given.
  static String problemForModel(String error) => error
      .replaceAll(_toolAmount, _modelAmount)
      .replaceFirst(RegExp(r'^arguments\.'), '');

  /// A tool result as shown to the model. [now] names the days of its dates.
  static Map<String, Object?> resultForModel(
    Map<String, Object?> result, {
    required DateTime now,
  }) => _mapForModel(result, now);

  static Map<String, Object?> _mapForModel(
    Map<Object?, Object?> source,
    DateTime now,
  ) {
    final currency = source['currency'];
    return {
      for (final entry in source.entries)
        if ('${entry.key}' case final key)
          if (_amountOf(key, entry.value, currency) case final amount?)
            key.substring(0, key.length - _minorSuffix.length): amount
          else
            key: _valueForModel(key, entry.value, now),
      'day': ?_dayOf(source, now),
    };
  }

  /// "Wednesday, tomorrow". The model confused days when it had to work them
  /// out from a date.
  static String? _dayOf(Map<Object?, Object?> item, DateTime now) {
    final value = [
      for (final key in const [
        'at',
        'start_at',
        'first_day',
        'trigger_at',
        'occurred_on',
      ])
        if (item[key] case final String text) text,
    ].firstOrNull;
    final instant = value == null ? null : DateTime.tryParse(value);
    if (instant == null) return null;
    final day = instant.toLocal();
    final offset = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    return [
      _weekdays[day.weekday - 1],
      ?switch (offset) {
        -1 => 'yesterday',
        0 => 'today',
        1 => 'tomorrow',
        _ => null,
      },
    ].join(', ');
  }

  static String? _amountOf(String key, Object? value, Object? currency) {
    if (!key.endsWith(_minorSuffix) || value is! int) return null;
    if (currency is! String || !Money.isWellFormedCurrency(currency)) {
      return null;
    }
    return Money(minorUnits: value, currency: currency).format(locale: 'en');
  }

  static Object? _valueForModel(String key, Object? value, DateTime now) =>
      switch (value) {
        Map() => _mapForModel(value, now),
        List() => [for (final item in value) _valueForModel('', item, now)],
        String() when key == 'at' || key.endsWith('_at') => _localTime(value),
        _ => value,
      };

  /// `2026-12-28T17:40`, matching how the model is asked to write times.
  static String _localTime(String value) {
    final instant = DateTime.tryParse(value);
    if (instant == null || !instant.isUtc) return value;
    return instant.toLocal().toIso8601String().substring(0, 16);
  }

  /// Whether calls with this schema need dates worked out from today.
  static bool usesDates(Map<String, Object?> schema) {
    final properties = schema['properties'];
    return properties is Map &&
        properties.keys.any(
          (key) => key == 'month' || key == 'from' || '$key'.endsWith('_at'),
        );
  }

  static const _months = [
    ...['January', 'February', 'March', 'April', 'May', 'June', 'July'],
    ...['August', 'September', 'October', 'November', 'December'],
  ];

  /// "Tuesday, December 29, 2026, 1:45 AM". In digits only, the model said it
  /// did not know the date.
  static String describeNow(DateTime now) =>
      '${_weekdays[now.weekday - 1]}, ${_months[now.month - 1]} ${now.day}, '
      '${now.year}, ${(now.hour + 11) % 12 + 1}:'
      '${'${now.minute}'.padLeft(2, '0')} ${now.hour < 12 ? 'AM' : 'PM'}';

  /// Dates people usually refer to, already worked out.
  static String describeDates(DateTime now) {
    String date(DateTime day) => day.toIso8601String().substring(0, 10);
    // Calendar arithmetic, so a clock change never shifts the day.
    DateTime day(int offset) =>
        DateTime.utc(now.year, now.month, now.day + offset);
    String month(int offset) => DateTime.utc(
      now.year,
      now.month + offset,
    ).toIso8601String().substring(0, 7);
    final monday = 1 - now.weekday;
    return 'Now is ${_weekdays[now.weekday - 1]} '
        '${now.toIso8601String().substring(0, 16)}. '
        'Yesterday ${date(day(-1))}. Tomorrow ${date(day(1))}. '
        // Asked for Friday, the model otherwise picked another day.
        'Next ${[for (var i = 1; i <= 7; i++) '${_weekdays[(now.weekday - 1 + i) % 7]} ${date(day(i))}'].join(', ')}. '
        'This week ${date(day(monday))} to ${date(day(monday + 6))}. '
        'Next week ${date(day(monday + 7))} to ${date(day(monday + 13))}. '
        'This month ${month(0)}. Last month ${month(-1)}. '
        'Write times as local time, e.g. ${date(day(1))}T09:00.';
  }
}
