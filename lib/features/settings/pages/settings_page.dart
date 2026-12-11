import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/constants/ui_limits.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/section_header.dart';
import '../../history/pages/task_history_page.dart';
import '../../testing/pages/ai_runtime_test_page.dart';
import '../controllers/permission_mode_controller.dart';
import '../controllers/text_scale_controller.dart';
import '../controllers/theme_controller.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Settings: appearance, tools, permissions, and about.
///
/// Opened from the account action in the shell app bar; it is not a primary
/// navigation destination.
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
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        children: [
          const SectionHeader(title: AppStrings.appearanceSection),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.themeModeLabel,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text(AppStrings.themeSystem),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text(AppStrings.themeLight),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text(AppStrings.themeDark),
                        ),
                      ],
                      selected: {themeMode},
                      showSelectedIcon: false,
                      onSelectionChanged: (selection) =>
                          themeController.setMode(selection.first),
                    ),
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
                      Text(
                        '${(textScale * 100).round()}%',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: textScale,
                    min: TextScaleLimits.min,
                    max: TextScaleLimits.max,
                    divisions: TextScaleLimits.divisions,
                    label: '${(textScale * 100).round()}%',
                    onChanged: textScaleController.previewScale,
                    onChangeEnd: (_) => textScaleController.commitScale(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: AppStrings.toolsSection),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Symbols.history_rounded),
                  title: const Text(AppStrings.taskHistory),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: openHistory,
                ),
                const Divider(indent: AppSpacing.lg, endIndent: AppSpacing.lg),
                ListTile(
                  leading: const Icon(Symbols.science_rounded),
                  title: const Text(AppStrings.aiRuntimeTest),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: openAiRuntimeTest,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: AppStrings.permissionsSection),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: permissionMode.when(
                data: (mode) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: mode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: AppStrings.permissionPromptModeLabel,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: PermissionPromptMode.askEveryTime,
                          child: Text(AppStrings.permissionAskEveryTime),
                        ),
                        DropdownMenuItem(
                          value: PermissionPromptMode.askDestructive,
                          child: Text(AppStrings.permissionAskDestructive),
                        ),
                        DropdownMenuItem(
                          value: PermissionPromptMode.neverAsk,
                          child: Text(AppStrings.permissionNeverAsk),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) permissionController.setMode(value);
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      switch (mode) {
                        PermissionPromptMode.askEveryTime =>
                          AppStrings.permissionAskEveryTimeDescription,
                        PermissionPromptMode.neverAsk =>
                          AppStrings.permissionNeverAskDescription,
                        _ => AppStrings.permissionAskDestructiveDescription,
                      },
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader(title: AppStrings.aboutSection),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppConstants.appTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    AppConstants.appTagline,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    AppStrings.aboutDescription,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
