import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_status_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../agent/models/cancellation_report.dart';

/// Safe, plain-language summary of a cancelled run's cleanup outcome.
class CancellationReportSection extends StatelessWidget {
  const CancellationReportSection({super.key, required this.report});

  final CancellationReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (report.tone) {
      CancellationReportTone.info => theme.colorScheme.onSurfaceVariant,
      CancellationReportTone.warning => AppStatusColors.of(context).warning,
      CancellationReportTone.problem => theme.colorScheme.error,
    };
    final icon = switch (report.tone) {
      CancellationReportTone.info => Symbols.info_rounded,
      CancellationReportTone.warning => Symbols.warning_amber_rounded,
      CancellationReportTone.problem => Symbols.error_outline_rounded,
    };

    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: AppSizes.iconSm, color: color),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  report.headline,
                  style: theme.textTheme.titleSmall?.copyWith(color: color),
                ),
              ),
            ],
          ),
          for (final line in report.lines)
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.xxs,
                left: AppSizes.iconSm + AppSpacing.xs,
              ),
              child: Text(line, style: theme.textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}
