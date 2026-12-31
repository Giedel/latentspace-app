import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/finance/exchange_rate_service.dart';
import '../../../core/finance/money.dart';
import '../../../core/preferences/app_preferences.dart';

/// Persisted preferred display currency (ISO-4217 uppercase code).
///
/// Stored amounts are never rewritten when this changes; summaries convert at
/// render time using [exchangeRatesProvider].
class CurrencyController extends Notifier<String> {
  CurrencyController({this.initial = AppPreferences.fallbackCurrency});

  final String initial;

  @override
  String build() => initial;

  /// Applies the saved value after the startup screen has rendered.
  void applyStartupPreference(String currency) {
    final normalized = currency.trim().toUpperCase();
    if (Money.isWellFormedCurrency(normalized) && state != normalized) {
      state = normalized;
    }
  }

  Future<void> setCurrency(String currency) async {
    final normalized = currency.trim().toUpperCase();
    if (!Money.isWellFormedCurrency(normalized) || normalized == state) return;
    state = normalized;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.defaultCurrency, normalized);
    } catch (error) {
      debugPrint('Failed to persist default currency: $error');
    }
  }
}

final defaultCurrencyProvider = NotifierProvider<CurrencyController, String>(
  CurrencyController.new,
);

/// Injectable live FX client so tests never touch the network.
final exchangeRateServiceProvider = Provider<ExchangeRateService>(
  (ref) => ExchangeRateService(),
);

/// Injectable clock for FX cache freshness checks.
final exchangeRateClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Cached and live-refreshed FX rates anchored to [defaultCurrencyProvider].
final exchangeRatesProvider = FutureProvider<ExchangeRatesSnapshot?>((
  ref,
) async {
  final base = ref.watch(defaultCurrencyProvider);
  final settings = ref.watch(settingsRepositoryProvider);
  final service = ref.watch(exchangeRateServiceProvider);
  final now = ref.watch(exchangeRateClockProvider)();

  ExchangeRatesSnapshot? cached;
  try {
    final raw = await settings.getString(PreferenceKeys.exchangeRatesCache);
    cached = ExchangeRatesSnapshot.fromJsonString(raw);
  } catch (_) {
    cached = null;
  }

  if (cached != null && cached.baseCurrency == base && !cached.isStale(now)) {
    return cached;
  }

  try {
    final fresh = await service.fetchLatest(base);
    try {
      await settings.setString(
        PreferenceKeys.exchangeRatesCache,
        fresh.toJsonString(),
      );
    } catch (error) {
      debugPrint('Failed to cache exchange rates: $error');
    }
    return fresh;
  } catch (error) {
    debugPrint('Failed to fetch live exchange rates: $error');
    return cached;
  }
});

/// Forces a fresh FX download ignoring cache age.
Future<ExchangeRatesSnapshot?> refreshExchangeRates(WidgetRef ref) async {
  final base = ref.read(defaultCurrencyProvider);
  final settings = ref.read(settingsRepositoryProvider);
  final service = ref.read(exchangeRateServiceProvider);
  final fresh = await service.fetchLatest(base);
  await settings.setString(
    PreferenceKeys.exchangeRatesCache,
    fresh.toJsonString(),
  );
  ref.invalidate(exchangeRatesProvider);
  return fresh;
}
