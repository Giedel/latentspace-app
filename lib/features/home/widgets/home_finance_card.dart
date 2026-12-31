import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/finance/exchange_rate_service.dart';
import '../../../core/finance/finance_insights.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../finances/utils/finance_display.dart';
import '../../finances/widgets/finance_meter.dart';
import '../../settings/controllers/currency_controller.dart';
import '../providers/home_providers.dart';
import 'home_card.dart';

/// The month's spending in the selected display currency.
class HomeFinanceCard extends ConsumerWidget {
  const HomeFinanceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targetCurrency = ref.watch(defaultCurrencyProvider);
    final rates = ref.watch(exchangeRatesProvider).value;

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
            data: (currencies) => _Currency(
              finance: _combineToCurrency(
                currencies,
                targetCurrency: targetCurrency,
                rates: rates,
              ),
            ),
          ),
    );
  }

  static HomeFinance _combineToCurrency(
    List<HomeFinance> currencies, {
    required String targetCurrency,
    required ExchangeRatesSnapshot? rates,
  }) {
    if (currencies.isEmpty) {
      return HomeFinance(
        currency: targetCurrency,
        spentMinor: 0,
        budgetSpentMinor: 0,
        budgetLimitMinor: 0,
        safeToSpend: null,
      );
    }

    var spentMinor = 0;
    var budgetSpentMinor = 0;
    var budgetLimitMinor = 0;
    var hasSafe = false;
    var safeLeft = 0;
    var daysLeft = 1;

    for (final item in currencies) {
      int convert(int value) {
        if (item.currency == targetCurrency) return value;
        if (rates == null) return 0;
        return rates.convertMinorUnits(
              minorUnits: value,
              fromCurrency: item.currency,
              toCurrency: targetCurrency,
            ) ??
            0;
      }

      spentMinor += convert(item.spentMinor);
      budgetSpentMinor += convert(item.budgetSpentMinor);
      budgetLimitMinor += convert(item.budgetLimitMinor);
      if (item.safeToSpend case final safe?) {
        hasSafe = true;
        safeLeft += convert(safe.leftMinor);
        daysLeft = safe.daysLeft;
      }
    }

    return HomeFinance(
      currency: targetCurrency,
      spentMinor: spentMinor,
      budgetSpentMinor: budgetSpentMinor,
      budgetLimitMinor: budgetLimitMinor,
      safeToSpend: hasSafe
          ? SafeToSpend(leftMinor: safeLeft, daysLeft: daysLeft)
          : null,
    );
  }
}

class _Currency extends StatelessWidget {
  const _Currency({required this.finance});

  final HomeFinance finance;

  static const _nearlyUsedPercent = 90;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final HomeFinance(
      :currency,
      :safeToSpend,
      budgetSpentMinor: spent,
      budgetLimitMinor: limit,
    ) = finance;
    final percent = limit == 0 ? 0 : spent * 100 ~/ limit;
    final useColumns =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.medium &&
        !isLargeText(context);

    final spentFigure = _Figure(
      label: 'Spent',
      value: financeMoneyLabel(finance.spentMinor, currency),
    );
    final safeFigure = safeToSpend == null
        ? null
        : _Figure(
            label: 'Safe to spend',
            value: financeMoneyLabel(safeToSpend.perDayMinor, currency),
            suffix: '/day',
            valueColor: colors.primary,
          );
    final budgetMeter = limit > 0
        ? _BudgetPace(
            spentLabel: financeMoneyLabel(spent, currency),
            limitLabel: financeMoneyLabel(limit, currency),
            percent: percent,
            value: (spent / limit).clamp(0.0, 1.0),
            color: spent > limit
                ? colors.error
                : percent >= _nearlyUsedPercent
                ? AppStatusColors.of(context).warning
                : colors.primary,
          )
        : null;

    if (useColumns) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xl,
        children: [
          spentFigure,
          ?safeFigure,
          if (budgetMeter != null) Expanded(child: budgetMeter),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.xxl,
          runSpacing: AppSpacing.sm,
          children: [spentFigure, ?safeFigure],
        ),
        if (budgetMeter != null) ...[
          const SizedBox(height: AppSpacing.md),
          budgetMeter,
        ],
      ],
    );
  }
}

class _BudgetPace extends StatelessWidget {
  const _BudgetPace({
    required this.spentLabel,
    required this.limitLabel,
    required this.percent,
    required this.value,
    required this.color,
  });

  final String spentLabel;
  final String limitLabel;
  final int percent;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Budgets',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            Text(
              '$percent%',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        FinanceMeter(value: value, color: color),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '$spentLabel of $limitLabel',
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
