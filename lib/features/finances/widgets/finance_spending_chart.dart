import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_category_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/large_text.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../models/finance_filter.dart';
import '../utils/finance_display.dart';

/// Where the month's money went. A tap on a part lists its transactions.
class FinanceSpendingChart extends StatelessWidget {
  const FinanceSpendingChart({
    super.key,
    required this.slices,
    required this.selected,
    required this.onSelected,
  });

  /// At least one.
  final List<SpendingSlice> slices;
  final SpendingSlice? selected;

  /// Gets null when the selected part is tapped again.
  final ValueChanged<SpendingSlice?> onSelected;

  static const double _size = 152;

  void _toggle(SpendingSlice slice) =>
      onSelected(slice.isSameAs(selected) ? null : slice);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppCategoryColors.of(context);
    Color colorOf(SpendingSlice slice) => switch (slice.colorIndex) {
      final index? => palette.chart[index],
      null => palette.slate,
    };
    final currency = slices.first.currency;
    final total = slices.fold(0, (sum, slice) => sum + slice.expenseMinor);
    final donut = _Donut(
      slices: slices,
      colors: [for (final slice in slices) colorOf(slice)],
      selected: slices.indexWhere((slice) => slice.isSameAs(selected)),
      onTap: (index) => _toggle(slices[index]),
      center: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Spent',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            child: Text(
              financeMoneyLabel(total, currency),
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );
    final legend = Column(
      children: [
        for (final slice in slices)
          _LegendRow(
            slice: slice,
            color: colorOf(slice),
            isSelected: slice.isSameAs(selected),
            onTap: () => _toggle(slice),
          ),
      ],
    );

    return Column(
      key: ValueKey('finances-spending-$currency'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Spending by category',
          actionLabel: 'Show all',
          onAction: selected == null ? null : () => onSelected(null),
        ),
        AppSurface(
          tone: AppSurfaceTone.plain,
          elevated: true,
          radius: AppRadius.lg,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: LayoutBuilder(
            builder: (context, constraints) =>
                constraints.maxWidth < _size * 2.6 || isLargeText(context)
                ? Column(
                    children: [
                      donut,
                      const SizedBox(height: AppSpacing.sm),
                      legend,
                    ],
                  )
                : Row(
                    children: [
                      donut,
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: legend),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.slice,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  final SpendingSlice slice;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  static const double _swatch = 10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        key: ValueKey('finances-slice-${slice.label}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.xs),
        child: Ink(
          decoration: BoxDecoration(
            color: isSelected ? colors.secondaryContainer : null,
            borderRadius: BorderRadius.circular(AppRadius.xs),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Row(
                children: [
                  Container(
                    width: _swatch,
                    height: _swatch,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    // Wraps, so with large text the amount moves below.
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      children: [
                        Text(slice.label, style: theme.textTheme.bodySmall),
                        Text.rich(
                          TextSpan(
                            text: financeMoneyLabel(
                              slice.expenseMinor,
                              slice.currency,
                            ),
                            children: [
                              TextSpan(
                                text: '  ${slice.percent}%',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          style: theme.textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Donut extends StatelessWidget {
  const _Donut({
    required this.slices,
    required this.colors,
    required this.selected,
    required this.onTap,
    required this.center,
  });

  final List<SpendingSlice> slices;
  final List<Color> colors;

  /// The index of the selected slice, or -1.
  final int selected;
  final ValueChanged<int> onTap;
  final Widget center;

  static const double _thickness = 22;

  /// The slice at [position], or null in the hole and outside.
  int? _sliceAt(Offset position) {
    const radius = FinanceSpendingChart._size / 2;
    final offset = position - const Offset(radius, radius);
    // A little more than the ring, which is easier to hit.
    if (offset.distance > radius ||
        offset.distance < radius - _thickness - AppSpacing.md) {
      return null;
    }
    final turn =
        (math.atan2(offset.dy, offset.dx) + math.pi / 2) % (2 * math.pi);
    final total = slices.fold(0.0, (sum, slice) => sum + slice.expenseMinor);
    var end = 0.0;
    for (final (index, slice) in slices.indexed) {
      end += slice.expenseMinor / total * 2 * math.pi;
      if (turn <= end) return index;
    }
    return slices.length - 1;
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // The rows beside it say and do the same.
    child: GestureDetector(
      key: const ValueKey('finances-donut'),
      onTapUp: (details) {
        final index = _sliceAt(details.localPosition);
        if (index != null) onTap(index);
      },
      child: CustomPaint(
        size: const Size.square(FinanceSpendingChart._size),
        painter: _DonutPainter(
          values: [for (final slice in slices) slice.expenseMinor.toDouble()],
          colors: colors,
          selected: selected,
          thickness: _thickness,
        ),
        child: SizedBox.square(
          dimension: FinanceSpendingChart._size,
          child: Padding(
            padding: const EdgeInsets.all(_thickness + AppSpacing.sm),
            child: Center(child: center),
          ),
        ),
      ),
    ),
  );
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.values,
    required this.colors,
    required this.selected,
    required this.thickness,
  });

  final List<double> values;
  final List<Color> colors;
  final int selected;
  final double thickness;

  static const double _gap = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold(0.0, (sum, value) => sum + value);
    if (total <= 0) return;
    final radius = (size.shortestSide - thickness) / 2;
    final circle = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    final gap = values.length > 1 ? _gap / radius : 0.0;
    var start = -math.pi / 2;
    for (final (index, value) in values.indexed) {
      final sweep = value / total * 2 * math.pi;
      final isFaded = selected >= 0 && selected != index;
      canvas.drawArc(
        circle,
        start + gap / 2,
        // Even a tiny part stays visible.
        math.max(sweep - gap, gap / 2),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thickness
          ..color = colors[index].withValues(alpha: isFaded ? 0.3 : 1),
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      selected != oldDelegate.selected ||
      values.toString() != oldDelegate.values.toString() ||
      colors.toString() != oldDelegate.colors.toString();
}
