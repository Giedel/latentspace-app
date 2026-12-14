import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../models/permission_preset.dart';

/// One compact permission setting with a preset picker.
///
/// The whole row is the menu anchor: tapping the label, the current preset, or
/// the explanation opens the picker, so the touch target is the full row while
/// the current value stays a quiet text label instead of a bulky control. On
/// wide rows the value sits at the right edge of the label line; on narrow rows
/// it drops under the label so nothing overflows.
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
    final radius = BorderRadius.circular(AppRadius.md);

    return MenuAnchor(
      key: const ValueKey('permission-preset-dropdown'),
      alignmentOffset: const Offset(0, AppSpacing.xs),
      reservedPadding: const EdgeInsets.all(AppSpacing.sm),
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomStart,
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        elevation: const WidgetStatePropertyAll(2),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: AppSpacing.xs),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(232, 0)),
        maximumSize: const WidgetStatePropertyAll(Size(320, 360)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
      menuChildren: [
        for (final option in PermissionPreset.values)
          MenuItemButton(
            leadingIcon: SizedBox(
              width: AppSizes.iconSm,
              child: option == preset
                  ? Icon(
                      Symbols.check_rounded,
                      size: AppSizes.iconSm,
                      color: colors.primary,
                    )
                  : null,
            ),
            style: MenuItemButton.styleFrom(
              foregroundColor: option == preset
                  ? colors.primary
                  : colors.onSurface,
              textStyle: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: option == preset
                    ? FontWeight.w600
                    : FontWeight.w500,
              ),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
            ),
            onPressed: () {
              if (option != preset) onChanged(option);
            },
            child: Text(option.label, maxLines: 1),
          ),
      ],
      builder: (context, controller, child) {
        return Semantics(
          button: true,
          label: '${AppStrings.permissionPresetLabel}: ${preset.label}',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: radius,
              onTap: controller.isOpen ? controller.close : controller.open,
              hoverColor: colors.primary.withValues(alpha: 0.04),
              focusColor: colors.primary.withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.md,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final value = _PresetValue(preset: preset);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (constraints.maxWidth < 380) ...[
                          Text(
                            AppStrings.permissionPresetLabel,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          value,
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  AppStrings.permissionPresetLabel,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Flexible(child: value),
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
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The quiet current value: text plus a small chevron that hints at the menu.
class _PresetValue extends StatelessWidget {
  const _PresetValue({required this.preset});

  final PermissionPreset preset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            preset.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xxs),
        Icon(
          Symbols.expand_more_rounded,
          size: AppSizes.iconSm,
          color: colors.primary,
        ),
      ],
    );
  }
}
