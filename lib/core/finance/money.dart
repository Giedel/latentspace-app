import 'package:intl/intl.dart';

/// Outcome of parsing user text into [Money].
sealed class MoneyParseResult {
  const MoneyParseResult();
}

/// The parsed [Money] value.
final class MoneyParsed extends MoneyParseResult {
  const MoneyParsed(this.money);

  final Money money;
}

/// The input could not be parsed.
final class MoneyParseFailed extends MoneyParseResult {
  const MoneyParseFailed(this.error);

  final MoneyParseError error;
}

/// Why user text could not become [Money].
///
/// The errors carry no amounts, so they are safe to show to the user.
enum MoneyParseError {
  /// The text is empty or only whitespace.
  empty,

  /// The text is not a plain decimal number.
  invalidCharacters,

  /// The text has more decimals than the currency allows.
  tooManyDecimals,

  /// A negative amount was given where negatives are not allowed.
  negativeNotAllowed,

  /// The amount does not fit in a 64-bit integer.
  outOfRange,

  /// The currency code is not a three-letter ISO 4217 code.
  invalidCurrency,
}

/// An exact amount of money: integer minor units plus an ISO 4217 currency.
///
/// Money is never stored or calculated as a floating-point value. `1234` in
/// [minorUnits] with [currency] `USD` is exactly $12.34, and addition and
/// subtraction stay in whole minor units.
class Money {
  /// Creates an amount from [minorUnits] in [currency].
  ///
  /// Throws [ArgumentError] when [currency] is not three uppercase letters.
  Money({required this.minorUnits, required this.currency}) {
    if (!isWellFormedCurrency(currency)) {
      throw ArgumentError.value(
        currency,
        'currency',
        'must be a three-letter ISO 4217 code',
      );
    }
  }

  static final RegExp _currencyPattern = RegExp(r'^[A-Z]{3}$');
  static final RegExp _digitsOnly = RegExp(r'^\d+$');
  static final RegExp _groupedDigits = RegExp(r'^\d+$|^\d{1,3}(,\d{3})+$');

  /// The amount in minor units (for example cents).
  final int minorUnits;

  /// The ISO 4217 currency code, always three uppercase letters.
  final String currency;

  /// Whether [code] is shaped like an ISO 4217 currency code.
  static bool isWellFormedCurrency(String code) =>
      _currencyPattern.hasMatch(code);

  /// The number of decimals [currency] conventionally uses.
  static int decimalDigitsFor(String currency) {
    if (_zeroDecimalCurrencies.contains(currency)) return 0;
    if (_threeDecimalCurrencies.contains(currency)) return 3;
    if (_fourDecimalCurrencies.contains(currency)) return 4;
    return 2;
  }

  /// The symbol shown for [currency], or the code itself when unknown.
  static String symbolFor(String currency) =>
      _symbols[currency] ?? '$currency ';

  bool get isZero => minorUnits == 0;

  bool get isNegative => minorUnits < 0;

  /// Adds two amounts of the same currency.
  ///
  /// Throws [ArgumentError] when the currencies differ: money is never mixed
  /// or converted silently.
  Money operator +(Money other) {
    _requireSameCurrency(other);
    return Money(minorUnits: minorUnits + other.minorUnits, currency: currency);
  }

  /// Subtracts two amounts of the same currency.
  ///
  /// Throws [ArgumentError] when the currencies differ: money is never mixed
  /// or converted silently.
  Money operator -(Money other) {
    _requireSameCurrency(other);
    return Money(minorUnits: minorUnits - other.minorUnits, currency: currency);
  }

  void _requireSameCurrency(Money other) {
    if (other.currency != currency) {
      throw ArgumentError('Cannot combine amounts in different currencies');
    }
  }

  /// Formats the amount with the currency symbol and its decimal digits.
  ///
  /// [locale] controls the grouping and decimal separators; it does not change
  /// the currency. The major units are formatted as integers, so no
  /// floating-point value is ever involved.
  String format({String? locale}) {
    final digits = decimalDigitsFor(currency);
    final pattern = NumberFormat.decimalPattern(locale);
    final absolute = minorUnits.abs();
    var scale = 1;
    for (var i = 0; i < digits; i++) {
      scale *= 10;
    }
    final major = absolute ~/ scale;
    final minor = absolute % scale;

    final buffer = StringBuffer();
    if (isNegative) buffer.write('-');
    buffer.write(symbolFor(currency));
    buffer.write(pattern.format(major));
    if (digits > 0) {
      buffer.write(pattern.symbols.DECIMAL_SEP);
      buffer.write(minor.toString().padLeft(digits, '0'));
    }
    return buffer.toString();
  }

  /// Parses user text such as `1,234.56` into [currency].
  ///
  /// Accepts an optional sign, digits with optional comma grouping, and an
  /// optional fraction. Never throws for user input: every rejection is a
  /// [MoneyParseFailed] carrying a [MoneyParseError].
  static MoneyParseResult parse(
    String text, {
    required String currency,
    bool allowNegative = false,
  }) {
    if (!isWellFormedCurrency(currency)) {
      return const MoneyParseFailed(MoneyParseError.invalidCurrency);
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const MoneyParseFailed(MoneyParseError.empty);
    }

    var body = trimmed;
    var negative = false;
    if (body.startsWith('-') || body.startsWith('+')) {
      negative = body.startsWith('-');
      body = body.substring(1);
      if (body.isEmpty) {
        return const MoneyParseFailed(MoneyParseError.invalidCharacters);
      }
    }
    if (negative && !allowNegative) {
      return const MoneyParseFailed(MoneyParseError.negativeNotAllowed);
    }

    final dot = body.indexOf('.');
    final integerText = dot < 0 ? body : body.substring(0, dot);
    final fractionText = dot < 0 ? '' : body.substring(dot + 1);
    if (dot >= 0 &&
        (fractionText.isEmpty || !_digitsOnly.hasMatch(fractionText))) {
      return const MoneyParseFailed(MoneyParseError.invalidCharacters);
    }
    if (integerText.isNotEmpty && !_groupedDigits.hasMatch(integerText)) {
      return const MoneyParseFailed(MoneyParseError.invalidCharacters);
    }
    if (integerText.isEmpty && fractionText.isEmpty) {
      return const MoneyParseFailed(MoneyParseError.invalidCharacters);
    }

    final maxDecimals = decimalDigitsFor(currency);
    if (fractionText.length > maxDecimals) {
      return const MoneyParseFailed(MoneyParseError.tooManyDecimals);
    }
    final integerDigits = integerText.replaceAll(',', '');
    final paddedFraction = fractionText.padRight(maxDecimals, '0');
    final combined =
        '${integerDigits.isEmpty ? '0' : integerDigits}$paddedFraction';
    final parsed = int.tryParse(combined);
    if (parsed == null) {
      return const MoneyParseFailed(MoneyParseError.outOfRange);
    }
    return MoneyParsed(
      Money(minorUnits: negative ? -parsed : parsed, currency: currency),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Money &&
      other.minorUnits == minorUnits &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(minorUnits, currency);

  @override
  String toString() => 'Money($currency)';
}

/// Currencies whose smallest unit is the whole currency unit.
const Set<String> _zeroDecimalCurrencies = {
  'BIF',
  'CLP',
  'DJF',
  'GNF',
  'ISK',
  'JPY',
  'KMF',
  'KRW',
  'PYG',
  'RWF',
  'UGX',
  'VND',
  'VUV',
  'XAF',
  'XOF',
  'XPF',
};

/// Currencies subdivided into thousandths.
const Set<String> _threeDecimalCurrencies = {
  'BHD',
  'IQD',
  'JOD',
  'KWD',
  'LYD',
  'OMR',
  'TND',
};

/// Currencies subdivided into ten-thousandths.
const Set<String> _fourDecimalCurrencies = {'CLF', 'UYW'};

/// Display symbols; alphabetic symbols end with a space for readability.
const Map<String, String> _symbols = {
  'AED': 'د.إ',
  'ARS': r'$',
  'AUD': r'A$',
  'BDT': '৳',
  'BGN': 'лв',
  'BHD': 'د.ب',
  'BRL': r'R$',
  'CAD': r'CA$',
  'CHF': 'CHF ',
  'CLP': r'$',
  'CNY': '¥',
  'COP': r'$',
  'CZK': 'Kč',
  'DKK': 'kr ',
  'EGP': 'E£',
  'EUR': '€',
  'GBP': '£',
  'HKD': r'HK$',
  'HUF': 'Ft',
  'IDR': 'Rp ',
  'ILS': '₪',
  'INR': '₹',
  'IQD': 'ع.د',
  'ISK': 'kr ',
  'JOD': 'د.ا',
  'JPY': '¥',
  'KES': 'KSh ',
  'KRW': '₩',
  'KWD': 'د.ك',
  'LKR': 'Rs ',
  'LYD': 'ل.د',
  'MXN': r'MX$',
  'MYR': 'RM ',
  'NGN': '₦',
  'NOK': 'kr ',
  'NZD': r'NZ$',
  'OMR': '﷼',
  'PEN': 'S/',
  'PHP': '₱',
  'PKR': '₨',
  'PLN': 'zł',
  'QAR': '﷼',
  'RON': 'lei',
  'RUB': '₽',
  'SAR': '﷼',
  'SEK': 'kr ',
  'SGD': r'S$',
  'THB': '฿',
  'TND': 'د.ت',
  'TRY': '₺',
  'USD': r'$',
  'VND': '₫',
  'ZAR': 'R',
};
