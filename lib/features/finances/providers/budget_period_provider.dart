import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/preference_keys.dart';
import '../../../core/database/database_providers.dart';

/// How often an individual budget resets.
enum BudgetPeriod {
  weekly('Weekly', 7),
  monthly('Monthly', 30);

  const BudgetPeriod(this.label, this.approximateDays);

  final String label;
  final int approximateDays;

  /// Number of days in the period for [month].
  int daysIn(DateTime month) => switch (this) {
    BudgetPeriod.weekly => 7,
    BudgetPeriod.monthly => DateTime(month.year, month.month + 1, 0).day,
  };

  /// Whole minor units allowed per day (rounded down).
  int dailyMinor(int limitMinor, {DateTime? month}) {
    final days = month == null ? approximateDays : daysIn(month);
    return limitMinor ~/ days;
  }

  static BudgetPeriod parse(String? raw) =>
      raw == BudgetPeriod.weekly.name ? BudgetPeriod.weekly : BudgetPeriod.monthly;
}

/// Persisted per-category budget period map (`categoryId -> BudgetPeriod`).
class BudgetPeriodsController extends Notifier<Map<String, BudgetPeriod>> {
  @override
  Map<String, BudgetPeriod> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final raw = await ref
          .read(settingsRepositoryProvider)
          .getString(PreferenceKeys.financeBudgetPeriods);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final parsed = <String, BudgetPeriod>{
        for (final entry in decoded.entries)
          if (entry.value is String)
            entry.key: BudgetPeriod.parse(entry.value as String),
      };
      state = Map.unmodifiable(parsed);
    } catch (_) {
      // Keep default monthly periods on read failure.
    }
  }

  BudgetPeriod ofCategory(String categoryId) =>
      state[categoryId] ?? BudgetPeriod.monthly;

  Future<void> setPeriod(String categoryId, BudgetPeriod period) async {
    if (state[categoryId] == period) return;
    final next = <String, BudgetPeriod>{...state, categoryId: period};
    state = Map.unmodifiable(next);
    try {
      final encoded = jsonEncode({
        for (final entry in next.entries) entry.key: entry.value.name,
      });
      await ref
          .read(settingsRepositoryProvider)
          .setString(PreferenceKeys.financeBudgetPeriods, encoded);
    } catch (_) {
      // Non-blocking UI preference.
    }
  }
}

final budgetPeriodsProvider =
    NotifierProvider<BudgetPeriodsController, Map<String, BudgetPeriod>>(
      BudgetPeriodsController.new,
    );
