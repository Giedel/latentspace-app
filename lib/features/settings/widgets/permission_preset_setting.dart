import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../models/permission_preset.dart';

/// SettingsSelectRow: A flex row (space-between, center aligned) consisting of:
/// • Info block (left): Vertical stack containing primary Label and muted Description text.
/// • Control block (right): Fixed-width SelectTrigger button displaying active value
///   and trailing chevron, linked to a SelectContent popover whose items render
///   two lines of text (title + short subtext) and a trailing checkmark (✓).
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

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.md,
      ),
      child: MenuAnchor(
        key: const ValueKey('permission-preset-dropdown'),
        alignmentOffset: const Offset(0, AppSpacing.xs),
        reservedPadding: const EdgeInsets.all(AppSpacing.sm),
        style: MenuStyle(
          alignment: AlignmentDirectional.bottomEnd,
          backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
          elevation: const WidgetStatePropertyAll(3),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: AppSpacing.xs),
          ),
          minimumSize: const WidgetStatePropertyAll(Size(268, 0)),
          maximumSize: const WidgetStatePropertyAll(Size(320, 420)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
        ),
        menuChildren: [
          for (final option in PermissionPreset.values)
            _PresetMenuItem(
              option: option,
              selected: option == preset,
              onPressed: () {
                if (option != preset) onChanged(option);
              },
            ),
        ],
        builder: (context, controller, child) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppStrings.permissionPresetLabel,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      preset.description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              _SelectTrigger(
                preset: preset,
                isOpen: controller.isOpen,
                onTap: controller.isOpen ? controller.close : controller.open,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Control block (right): Fixed-width SelectTrigger button displaying active value
/// and trailing chevron icon.
class _SelectTrigger extends StatelessWidget {
  const _SelectTrigger({
    required this.preset,
    required this.isOpen,
    required this.onTap,
  });

  final PermissionPreset preset;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Semantics(
      button: true,
      label: '${AppStrings.permissionPresetLabel}: ${preset.label}',
      child: SizedBox(
        key: const ValueKey('permission-preset-trigger'),
        width: 156,
        height: 40,
        child: Material(
          color: colors.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: InkWell(
            onTap: onTap,
            hoverColor: colors.primary.withValues(alpha: 0.04),
            focusColor: colors.primary.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      preset.shortLabel,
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
                    isOpen
                        ? Symbols.expand_less_rounded
                        : Symbols.expand_more_rounded,
                    size: AppSizes.iconSm,
                    color: colors.onSurfaceVariant,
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

/// SelectContent popover item: two lines of text (title + short subtext) and
/// a trailing active indicator (✓).
class _PresetMenuItem extends StatelessWidget {
  const _PresetMenuItem({
    required this.option,
    required this.selected,
    required this.onPressed,
  });

  final PermissionPreset option;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return MenuItemButton(
      trailingIcon: selected
          ? Icon(
              Symbols.check_rounded,
              size: AppSizes.iconSm,
              color: colors.primary,
            )
          : null,
      style: MenuItemButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      onPressed: onPressed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            option.label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: selected ? colors.primary : colors.onSurface,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            option.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
