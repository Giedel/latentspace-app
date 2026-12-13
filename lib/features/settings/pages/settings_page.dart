import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/constants/ui_limits.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/section_header.dart';
import '../../history/pages/task_history_page.dart';
import '../../testing/pages/ai_runtime_test_page.dart';
import '../controllers/permission_mode_controller.dart';
import '../controllers/text_scale_controller.dart';
import '../controllers/theme_controller.dart';

/// Settings: appearance, tools, permissions, and about.
///
/// Opened from the account action in the shell app bar; it is not a primary
/// navigation destination. The theme modes and text-size behavior are
/// unchanged; only their presentation has been refreshed.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeControllerProvider);
    final textScale = ref.watch(textScaleControllerProvider);
    final themeController = ref.read(themeModeControllerProvider.notifier);
    final textScaleController = ref.read(textScaleControllerProvider.notifier);
    final permissionMode = ref.watch(permissionModeControllerProvider);
    final permissionController = ref.read(
      permissionModeControllerProvider.notifier,
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    void openHistory() {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const TaskHistoryPage()));
    }

    void openAiRuntimeTest() {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const AiRuntimeTestPage()),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.navSettings)),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.xxxl,
        ),
        children: [
          AppReveal(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PERSONALIZE', style: _overline(theme)),
                const SizedBox(height: AppSpacing.sm),
                Text('Make it yours.', style: theme.textTheme.displaySmall),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'A quiet place to tune how LatentSpace looks, reads, and '
                  'asks for permission.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          const SectionHeader(title: AppStrings.appearanceSection),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      AppStrings.themeModeLabel,
                      style: theme.textTheme.titleSmall,
                    ),
                    const Spacer(),
                    Text(
                      _themeModeLabel(themeMode),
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
                        selected: themeMode == ThemeMode.system,
                        onTap: () => themeController.setMode(ThemeMode.system),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _ThemeOption(
                        label: AppStrings.themeLight,
                        icon: Symbols.light_mode_rounded,
                        selected: themeMode == ThemeMode.light,
                        onTap: () => themeController.setMode(ThemeMode.light),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _ThemeOption(
                        label: AppStrings.themeDark,
                        icon: Symbols.dark_mode_rounded,
                        selected: themeMode == ThemeMode.dark,
                        onTap: () => themeController.setMode(ThemeMode.dark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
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
                        '${(textScale * 100).round()}%',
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
                        value: textScale,
                        min: TextScaleLimits.min,
                        max: TextScaleLimits.max,
                        divisions: TextScaleLimits.divisions,
                        label: '${(textScale * 100).round()}%',
                        onChanged: textScaleController.previewScale,
                        onChangeEnd: (_) => textScaleController.commitScale(),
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
                  'Adjusts the size of text across the app on top of your '
                  'device setting.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: AppStrings.toolsSection),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Column(
              children: [
                _SettingsRow(
                  icon: Symbols.history_rounded,
                  title: AppStrings.taskHistory,
                  subtitle: 'Review finished agent work',
                  onTap: openHistory,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: Divider(
                    color: colors.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                _SettingsRow(
                  icon: Symbols.science_rounded,
                  title: AppStrings.aiRuntimeTest,
                  subtitle: 'Manage and test local models',
                  onTap: openAiRuntimeTest,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: AppStrings.permissionsSection),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: permissionMode.when(
              data: (mode) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.permissionPromptModeLabel,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _PermissionOption(
                    label: AppStrings.permissionAskEveryTime,
                    description: AppStrings.permissionAskEveryTimeDescription,
                    selected: mode == PermissionPromptMode.askEveryTime,
                    onTap: () => permissionController.setMode(
                      PermissionPromptMode.askEveryTime,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _PermissionOption(
                    label: AppStrings.permissionAskDestructive,
                    description: AppStrings.permissionAskDestructiveDescription,
                    selected: mode == PermissionPromptMode.askDestructive,
                    onTap: () => permissionController.setMode(
                      PermissionPromptMode.askDestructive,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _PermissionOption(
                    label: AppStrings.permissionNeverAsk,
                    description: AppStrings.permissionNeverAskDescription,
                    selected: mode == PermissionPromptMode.neverAsk,
                    onTap: () => permissionController.setMode(
                      PermissionPromptMode.neverAsk,
                    ),
                  ),
                ],
              ),
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, _) => Text('$error'),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: AppStrings.aboutSection),
          AppSurface(
            tone: AppSurfaceTone.plain,
            border: true,
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [colors.primary, colors.tertiary],
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: const Icon(
                        Symbols.auto_awesome_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppConstants.appTitle,
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            AppConstants.appTagline,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              letterSpacing: 0.2,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  AppStrings.aboutDescription,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static TextStyle? _overline(ThemeData theme) {
    return theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.primary,
      letterSpacing: 1.5,
      fontWeight: FontWeight.w700,
    );
  }

  static String _themeModeLabel(ThemeMode mode) {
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
        border: Border.all(
          color: selected
              ? colors.primary.withValues(alpha: 0.35)
              : Colors.transparent,
          width: 1.2,
        ),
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

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        hoverColor: colors.primary.withValues(alpha: 0.04),
        focusColor: colors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          child: Row(
            children: [
              AppIconBadge(icon: icon, size: 38, iconSize: AppSizes.iconSm),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Symbols.chevron_right_rounded,
                size: AppSizes.iconMd,
                color: colors.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionOption extends StatelessWidget {
  const _PermissionOption({
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String description;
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
            ? colors.primary.withValues(alpha: 0.07)
            : colors.surfaceContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: selected
              ? colors.primary.withValues(alpha: 0.28)
              : Colors.transparent,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          hoverColor: colors.primary.withValues(alpha: 0.04),
          focusColor: colors.primary.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: AppMotion.base,
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? colors.primary : Colors.transparent,
                    border: Border.all(
                      color: selected
                          ? colors.primary
                          : colors.outline.withValues(alpha: 0.5),
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Symbols.check_rounded,
                          size: 13,
                          color: colors.onPrimary,
                        )
                      : null,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: selected ? colors.primary : colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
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
