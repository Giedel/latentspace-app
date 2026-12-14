import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../models/permission_preset.dart';

/// One compact permission setting with a preset dropdown.
///
/// On wide rows the dropdown sits to the right of the label; on narrow rows the
/// label and the dropdown stack so the row wraps cleanly. The description under
/// the row explains what the selected preset actually does at runtime, which is
/// kept because it is a safety decision.
class PermissionPresetSetting extends StatelessWidget {
  const PermissionPresetSetting({
    super.key,
    required this.preset,
    required this.onChanged,
  });

  final PermissionPreset preset;
  final ValueChanged<PermissionPreset> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const label = AppStrings.permissionPresetLabel;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.md,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 340;
          final dropdown = SizedBox(
            width: narrow ? constraints.maxWidth : 250,
            child: _PresetDropdown(preset: preset, onChanged: onChanged),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (narrow) ...[
                Text(label, style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.sm),
                dropdown,
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Text(label, style: theme.textTheme.titleSmall),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    dropdown,
                  ],
                ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                preset.description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PresetDropdown extends StatelessWidget {
  const _PresetDropdown({required this.preset, required this.onChanged});

  final PermissionPreset preset;
  final ValueChanged<PermissionPreset> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<PermissionPreset>(
          key: const ValueKey('permission-preset-dropdown'),
          value: preset,
          isExpanded: true,
          isDense: true,
          itemHeight: null,
          borderRadius: BorderRadius.circular(AppRadius.md),
          icon: Icon(
            Symbols.expand_more_rounded,
            size: AppSizes.iconSm,
            color: colors.onSurfaceVariant,
          ),
          style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurface),
          selectedItemBuilder: (context) => [
            for (final option in PermissionPreset.values)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
          ],
          items: [
            for (final option in PermissionPreset.values)
              DropdownMenuItem<PermissionPreset>(
                value: option,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Text(option.label),
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null && value != preset) onChanged(value);
          },
        ),
      ),
    );
  }
}
