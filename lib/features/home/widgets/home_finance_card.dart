import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../finances/utils/finance_display.dart';
import '../../finances/widgets/finance_meter.dart';
import '../providers/home_providers.dart';
import 'home_card.dart';

/// The month's spending in a few figures, each currency on its own.
class HomeFinanceCard extends ConsumerWidget {
  const HomeFinanceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => HomeCard(
    key: const ValueKey('home-finances'),
    icon: Symbols.account_balance_wallet_rounded,
    color: AppCategoryColors.of(context).amber,
    title: 'Finances',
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
          data: (currencies) => currencies.isEmpty
              ? const HomeCardMessage(
                  icon: Symbols.savings_rounded,
                  text: 'No spending recorded this month.',
                )
              : Column(
                  spacing: AppSpacing.md,
                  children: [
                    for (final item in currencies) _Currency(finance: item),
                  ],
                ),
        ),
  );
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.xxl,
          runSpacing: AppSpacing.sm,
          children: [
            _Figure(
              label: 'Spent this month',
              value: financeMoneyLabel(finance.spentMinor, currency),
            ),
            if (safeToSpend != null)
              _Figure(
                label: 'Safe to spend a day',
                value: financeMoneyLabel(safeToSpend.perDayMinor, currency),
              ),
          ],
        ),
        if (limit > 0) ...[
          const SizedBox(height: AppSpacing.md),
          FinanceMeter(
            value: (spent / limit).clamp(0.0, 1.0),
            color: spent > limit
                ? colors.error
                : percent >= _nearlyUsedPercent
                ? AppStatusColors.of(context).warning
                : colors.primary,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Budgets: ${financeMoneyLabel(spent, currency)} of '
            '${financeMoneyLabel(limit, currency)} ($percent%)',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
