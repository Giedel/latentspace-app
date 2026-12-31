import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/finance/exchange_rate_service.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../finances/providers/budget_period_provider.dart';
import '../../finances/providers/finance_providers.dart';
import '../../finances/utils/finance_display.dart';
import '../../settings/controllers/currency_controller.dart';
import '../providers/home_providers.dart';
import 'home_card.dart';

/// The month's spending and the sum of each budget's remaining daily share.
class HomeFinanceCard extends ConsumerWidget {
  const HomeFinanceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetCurrency = ref.watch(defaultCurrencyProvider);
    final rates = ref.watch(exchangeRatesProvider).value;
    final periods = ref.watch(budgetPeriodsProvider);
    final now = ref.watch(financeClockProvider)();

    return HomeCard(
      key: const ValueKey('home-finances'),
      icon: Symbols.account_balance_wallet_rounded,
      color: AppCategoryColors.of(context).amber,
      title: 'Finances',
      actionLabel: 'Details',
      onOpen: () => ref
          .read(appNavigationGatewayProvider)
          .openDestination(ApplicationDestinationId.finances),
      child: ref
          .watch(homeFinanceProvider)
          .when(
            skipLoadingOnRefresh: true,
            skipLoadingOnReload: true,
            loading: () => const AppSkeleton(
              label: 'Loading finances',
              child: SkeletonTile(),
            ),
            error: (_, _) => HomeCardError(
              what: 'Your finances',
              onRetry: () => ref.invalidate(homeFinanceProvider),
            ),
            data: (currencies) {
              final (
                :spentMinor,
                :remainingPerDayMinor,
                :hasBudgets,
              ) = _computeTotals(
                currencies,
                targetCurrency: targetCurrency,
                rates: rates,
                periods: periods,
                month: now,
              );
              return _Currency(
                currency: targetCurrency,
                spentMinor: spentMinor,
                remainingPerDayMinor: remainingPerDayMinor,
                hasBudgets: hasBudgets,
                leftOut: financeLeftOutNotice(
                  [for (final item in currencies) item.currency],
                  target: targetCurrency,
                  rates: rates,
                ),
              );
            },
          ),
    );
  }

  static ({int spentMinor, int remainingPerDayMinor, bool hasBudgets})
  _computeTotals(
    List<HomeFinance> currencies, {
    required String targetCurrency,
    required ExchangeRatesSnapshot? rates,
    required Map<String, BudgetPeriod> periods,
    required DateTime month,
  }) {
    int convert(int value, String from) {
      if (from == targetCurrency) return value;
      if (rates == null) return 0;
      return rates.convertMinorUnits(
            minorUnits: value,
            fromCurrency: from,
            toCurrency: targetCurrency,
          ) ??
          0;
    }

    var spentMinor = 0;
    var remainingPerDayMinor = 0;
    var hasBudgets = false;

    for (final item in currencies) {
      spentMinor += convert(item.spentMinor, item.currency);
      for (final budget in item.budgetProgress) {
        hasBudgets = true;
        final period = periods[budget.categoryId] ?? BudgetPeriod.monthly;
        final remaining = budget.remainingMinor > 0 ? budget.remainingMinor : 0;
        final dailyInSource = period.dailyMinor(remaining, month: month);
        remainingPerDayMinor += convert(dailyInSource, budget.currency);
      }
    }

    return (
      spentMinor: spentMinor,
      remainingPerDayMinor: remainingPerDayMinor,
      hasBudgets: hasBudgets,
    );
  }
}

class _Currency extends StatelessWidget {
  const _Currency({
    required this.currency,
    required this.spentMinor,
    required this.remainingPerDayMinor,
    required this.hasBudgets,
    required this.leftOut,
  });

  final String currency;
  final int spentMinor;
  final int remainingPerDayMinor;
  final bool hasBudgets;

  /// Says which amounts the figures leave out, if any.
  final String? leftOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final figures = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _Figure(
            label: 'Spent',
            value: financeMoneyLabel(spentMinor, currency),
          ),
        ),
        Expanded(
          child: _Figure(
            label: 'Remaining budget',
            value: financeMoneyLabel(
              hasBudgets ? remainingPerDayMinor : 0,
              currency,
            ),
            suffix: hasBudgets ? '/day' : null,
            valueColor: colors.primary,
          ),
        ),
      ],
    );
    if (leftOut == null) return figures;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        figures,
        Text(
          leftOut!,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    this.suffix,
    this.valueColor,
  });

  final String label;
  final String value;
  final String? suffix;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text.rich(
          TextSpan(
            text: value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor ?? colors.onSurface,
            ),
            children: [
              if (suffix != null)
                TextSpan(
                  text: suffix,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
