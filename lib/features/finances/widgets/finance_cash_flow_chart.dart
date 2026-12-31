import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/finance/finance_insights.dart';
import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../utils/finance_display.dart';

/// Income beside expenses for the last six months. The figures of the chosen
/// month are written above the bars.
class FinanceCashFlowChart extends StatefulWidget {
  const FinanceCashFlowChart({super.key, required this.insights});

  final CurrencyInsights insights;

  @override
  State<FinanceCashFlowChart> createState() => _FinanceCashFlowChartState();
}

class _FinanceCashFlowChartState extends State<FinanceCashFlowChart> {
  static const double _plotHeight = 104;
  static const double _barWidth = 12;

  /// The month whose figures are shown, or null for the last one.
  int? _selected;

  @override
  void didUpdateWidget(FinanceCashFlowChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.insights.months.last.month !=
        widget.insights.months.last.month) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = AppCategoryColors.of(context).chart;
    final (incomeColor, expenseColor) = (palette[0], palette[1]);
    final currency = widget.insights.currency;
    final months = widget.insights.months;
    final selected = _selected ?? months.length - 1;
    final highest = months.fold(
      0,
      (most, flow) =>
          math.max(most, math.max(flow.incomeMinor, flow.expenseMinor)),
    );
    final top = financeAxisTop(highest, currency);

    Widget bar(int minor, Color color) => Container(
      width: _barWidth,
      height: minor == 0
          ? 0
          : math.max(minor / top * _plotHeight, AppSpacing.xxs),
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppSpacing.xs),
        ),
      ),
    );

    return Column(
      key: ValueKey('finances-cash-flow-$currency'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Last six months'),
        AppSurface(
          tone: AppSurfaceTone.plain,
          elevated: true,
          radius: AppRadius.lg,
          // Narrow at the sides, so each month is wide enough to tap.
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                financeMonthLabel(months[selected].month),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.xs,
                children: [
                  _Figure(
                    color: incomeColor,
                    label: 'Income',
                    amount: financeMoneyLabel(
                      months[selected].incomeMinor,
                      currency,
                    ),
                  ),
                  _Figure(
                    color: expenseColor,
                    label: 'Expenses',
                    amount: financeMoneyLabel(
                      months[selected].expenseMinor,
                      currency,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              ExcludeSemantics(
                child: Text(
                  financeCompactLabel(top, currency),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Divider(
                height: AppSizes.hairline,
                thickness: AppSizes.hairline,
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
              Row(
                children: [
                  for (final (index, flow) in months.indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: index == selected,
                        label:
                            '${financeMonthLabel(flow.month)}: income '
                            '${financeMoneyLabel(flow.incomeMinor, currency)}, '
                            'expenses '
                            '${financeMoneyLabel(flow.expenseMinor, currency)}',
                        excludeSemantics: true,
                        onTap: () => setState(() => _selected = index),
                        child: InkWell(
                          key: ValueKey('finances-flow-$index'),
                          borderRadius: BorderRadius.circular(AppRadius.xs),
                          onTap: () => setState(() => _selected = index),
                          child: Column(
                            children: [
                              Container(
                                height: _plotHeight,
                                alignment: Alignment.bottomCenter,
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  spacing: AppSpacing.xxs,
                                  children: [
                                    bar(flow.incomeMinor, incomeColor),
                                    bar(flow.expenseMinor, expenseColor),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.xs,
                                ),
                                child: FittedBox(
                                  child: Text(
                                    financeShortMonth(flow.month),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: index == selected
                                          ? colors.onSurface
                                          : colors.onSurfaceVariant,
                                      fontWeight: index == selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A series' colour and name with the amount of the chosen month, so it is the
/// legend too.
class _Figure extends StatelessWidget {
  const _Figure({
    required this.color,
    required this.label,
    required this.amount,
  });

  final Color color;
  final String label;
  final String amount;

  static const double _swatch = 10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: _swatch,
              height: _swatch,
              margin: const EdgeInsets.only(right: AppSpacing.xs),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(AppSpacing.xxs),
              ),
            ),
          ),
          TextSpan(
            text: '$label ',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          TextSpan(
            text: amount,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
      style: theme.textTheme.bodySmall,
    );
  }
}
