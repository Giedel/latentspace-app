import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/constants/ui_limits.dart';
import '../../../core/theme/app_tokens.dart';

/// Text scale slider.
///
/// The short description is kept on purpose: the slider changes text across the
/// whole app on top of the device setting, which is not obvious from the label.
class TextSizeSetting extends StatelessWidget {
  const TextSizeSetting({
    super.key,
    required this.scale,
    required this.onPreview,
    required this.onCommit,
  });

  final double scale;
  final ValueChanged<double> onPreview;
  final VoidCallback onCommit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  AppStrings.textSizeLabel,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  '${(scale * 100).round()}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Text(
                'A',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Slider(
                  value: scale,
                  min: TextScaleLimits.min,
                  max: TextScaleLimits.max,
                  divisions: TextScaleLimits.divisions,
                  label: '${(scale * 100).round()}%',
                  onChanged: onPreview,
                  onChangeEnd: (_) => onCommit(),
                ),
              ),
              Text(
                'A',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          Text(
            'Adjusts the size of text across the app on top of your device '
            'setting.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
