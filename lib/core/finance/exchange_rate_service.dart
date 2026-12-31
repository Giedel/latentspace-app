import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'money.dart';

/// Cached snapshot of live foreign-exchange rates relative to [baseCurrency].
class ExchangeRatesSnapshot {
  const ExchangeRatesSnapshot({
    required this.baseCurrency,
    required this.rates,
    required this.updatedAtUtc,
  });

  final String baseCurrency;

  /// Map from uppercase ISO-4217 currency code to units per 1 [baseCurrency].
  final Map<String, double> rates;

  /// When these rates were fetched or last updated by the upstream source.
  final DateTime updatedAtUtc;

  bool isStale(DateTime now, {Duration maxAge = const Duration(hours: 6)}) =>
      now.toUtc().difference(updatedAtUtc.toUtc()) > maxAge;

  /// Converts [minorUnits] from [fromCurrency] into [toCurrency].
  ///
  /// Returns [minorUnits] unchanged when the currencies already match. Returns
  /// null when either currency is missing from [rates] or has a non-positive
  /// rate so callers never fabricate a conversion.
  int? convertMinorUnits({
    required int minorUnits,
    required String fromCurrency,
    required String toCurrency,
  }) {
    final from = fromCurrency.toUpperCase();
    final to = toCurrency.toUpperCase();
    if (from == to) return minorUnits;

    final fromRate = from == baseCurrency ? 1.0 : rates[from];
    final toRate = to == baseCurrency ? 1.0 : rates[to];
    if (fromRate == null ||
        toRate == null ||
        !fromRate.isFinite ||
        !toRate.isFinite ||
        fromRate <= 0 ||
        toRate <= 0) {
      return null;
    }

    final fromScale = math.pow(10, Money.decimalDigitsFor(from)).toDouble();
    final toScale = math.pow(10, Money.decimalDigitsFor(to)).toDouble();
    final majorInFrom = minorUnits / fromScale;
    final majorInTo = (majorInFrom / fromRate) * toRate;
    return (majorInTo * toScale).round();
  }

  String toJsonString() => jsonEncode({
    'baseCurrency': baseCurrency,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'rates': rates,
  });

  static ExchangeRatesSnapshot? fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final base = decoded['baseCurrency'];
      final updatedRaw = decoded['updatedAtUtc'];
      final ratesRaw = decoded['rates'];
      if (base is! String ||
          !Money.isWellFormedCurrency(base) ||
          updatedRaw is! String ||
          ratesRaw is! Map<String, dynamic>) {
        return null;
      }
      final updated = DateTime.tryParse(updatedRaw)?.toUtc();
      if (updated == null) return null;
      final rates = <String, double>{};
      for (final entry in ratesRaw.entries) {
        final value = entry.value;
        if (Money.isWellFormedCurrency(entry.key) &&
            value is num &&
            value.isFinite &&
            value > 0) {
          rates[entry.key] = value.toDouble();
        }
      }
      if (rates.isEmpty) return null;
      return ExchangeRatesSnapshot(
        baseCurrency: base,
        rates: Map.unmodifiable(rates),
        updatedAtUtc: updated,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Fetches live exchange rates with broad ISO-4217 currency coverage.
///
/// Only the three-letter base currency code is sent over the network; user
/// amounts and transactions never leave the device.
class ExchangeRateService {
  ExchangeRateService({http.Client? client, DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _clock = clock ?? DateTime.now;

  final http.Client _client;
  final DateTime Function() _clock;

  static const Duration requestTimeout = Duration(seconds: 8);

  /// Fetches live rates relative to [baseCurrency] from Open Exchange Rates API.
  Future<ExchangeRatesSnapshot> fetchLatest(String baseCurrency) async {
    final base = baseCurrency.trim().toUpperCase();
    if (!Money.isWellFormedCurrency(base)) {
      throw ArgumentError.value(baseCurrency, 'baseCurrency');
    }
    final uri = Uri.https('open.er-api.com', '/v6/latest/$base');
    final response = await _client.get(uri).timeout(requestTimeout);
    if (response.statusCode != 200) {
      throw Exception('Exchange rate request failed (${response.statusCode}).');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['result'] != 'success') {
      throw Exception('Exchange rate response was invalid.');
    }
    final ratesRaw = decoded['rates'];
    if (ratesRaw is! Map<String, dynamic>) {
      throw Exception('Exchange rate response had no rates.');
    }
    final rates = <String, double>{};
    for (final entry in ratesRaw.entries) {
      final code = entry.key.toUpperCase();
      final value = entry.value;
      if (Money.isWellFormedCurrency(code) &&
          value is num &&
          value.isFinite &&
          value > 0) {
        rates[code] = value.toDouble();
      }
    }
    if (rates.isEmpty) {
      throw Exception('Exchange rate response contained no usable rates.');
    }
    final updatedUnix = decoded['time_last_update_unix'];
    final updatedAtUtc = updatedUnix is num
        ? DateTime.fromMillisecondsSinceEpoch(
            updatedUnix.toInt() * 1000,
            isUtc: true,
          )
        : _clock().toUtc();
    return ExchangeRatesSnapshot(
      baseCurrency: base,
      rates: Map.unmodifiable(rates),
      updatedAtUtc: updatedAtUtc,
    );
  }
}

/// Curated list of widely used currencies shown first in the Settings picker.
const List<(String code, String name)> commonCurrencies = [
  ('USD', 'US Dollar'),
  ('EUR', 'Euro'),
  ('GBP', 'British Pound'),
  ('PHP', 'Philippine Peso'),
  ('JPY', 'Japanese Yen'),
  ('SGD', 'Singapore Dollar'),
  ('AUD', 'Australian Dollar'),
  ('CAD', 'Canadian Dollar'),
  ('CHF', 'Swiss Franc'),
  ('CNY', 'Chinese Yuan'),
  ('HKD', 'Hong Kong Dollar'),
  ('INR', 'Indian Rupee'),
  ('KRW', 'South Korean Won'),
  ('MYR', 'Malaysian Ringgit'),
  ('THB', 'Thai Baht'),
  ('IDR', 'Indonesian Rupiah'),
  ('VND', 'Vietnamese Dong'),
  ('TWD', 'New Taiwan Dollar'),
  ('NZD', 'New Zealand Dollar'),
  ('MXN', 'Mexican Peso'),
  ('BRL', 'Brazilian Real'),
  ('AED', 'UAE Dirham'),
  ('SAR', 'Saudi Riyal'),
  ('ZAR', 'South African Rand'),
  ('SEK', 'Swedish Krona'),
  ('NOK', 'Norwegian Krone'),
  ('DKK', 'Danish Krone'),
  ('PLN', 'Polish Zloty'),
  ('TRY', 'Turkish Lira'),
];
