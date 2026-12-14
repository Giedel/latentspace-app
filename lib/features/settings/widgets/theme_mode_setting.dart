import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';

/// Theme choice: one label row with system, light, and dark options.
class ThemeModeSetting extends StatelessWidget {
  const ThemeModeSetting({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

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
                  AppStrings.themeModeLabel,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(
                _modeLabel(mode),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _ThemeOption(
                  label: AppStrings.themeSystem,
                  icon: Symbols.brightness_auto_rounded,
                  selected: mode == ThemeMode.system,
                  onTap: () => onChanged(ThemeMode.system),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _ThemeOption(
                  label: AppStrings.themeLight,
                  icon: Symbols.light_mode_rounded,
                  selected: mode == ThemeMode.light,
                  onTap: () => onChanged(ThemeMode.light),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _ThemeOption(
                  label: AppStrings.themeDark,
                  icon: Symbols.dark_mode_rounded,
                  selected: mode == ThemeMode.dark,
                  onTap: () => onChanged(ThemeMode.dark),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _modeLabel(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.system => AppStrings.themeSystem,
      ThemeMode.light => AppStrings.themeLight,
      ThemeMode.dark => AppStrings.themeDark,
    };
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AnimatedContainer(
      duration: AppMotion.base,
      curve: AppMotion.standard,
      decoration: BoxDecoration(
        color: selected
            ? colors.primary.withValues(alpha: 0.09)
            : colors.surfaceContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          hoverColor: colors.primary.withValues(alpha: 0.04),
          focusColor: colors.primary.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.md,
            ),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: AppSizes.iconMd,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selected ? colors.primary : colors.onSurfaceVariant,
                    letterSpacing: 0.2,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
