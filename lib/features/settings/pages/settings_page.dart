import '../../../core/ai/application_knowledge/application_knowledge_models.dart';
import '../../../core/navigation/app_navigation_gateway.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_reveal.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../backup/pages/your_data_page.dart';
import '../../chat/controllers/voice_input_controller.dart';
import '../../history/pages/task_history_page.dart';
import '../../legal/pages/terms_page.dart';
import '../controllers/manual_input_controller.dart';
import '../controllers/permission_mode_controller.dart';
import '../controllers/text_scale_controller.dart';
import '../controllers/theme_controller.dart';
import '../controllers/voice_command_controller.dart';
import '../models/permission_preset.dart';
import '../widgets/currency_setting.dart';
import '../widgets/permission_preset_setting.dart';
import '../widgets/settings_row.dart';
import '../widgets/settings_search_field.dart';
import '../widgets/settings_section.dart';
import '../widgets/text_size_setting.dart';
import '../widgets/theme_mode_setting.dart';
import 'about_page.dart';

/// Settings: a searchable, flat list of every available setting.
///
/// Opened from the account action in the shell app bar; it is not a primary
/// navigation destination. The search field filters the entries by name across
/// every section, and the page has no card outlines or decoration markers: the
/// hierarchy comes from typography, spacing, and hairline row dividers.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _openHistory() {
    Navigator.of(context).push(
      AppPageRoute<void>(
        destination: ApplicationDestinationId.taskHistory,
        builder: (_) => const TaskHistoryPage(),
      ),
    );
  }

  void _openYourData() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const YourDataPage()));
  }

  void _openAbout() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const AboutPage()));
  }

  void _openTerms() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TermsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries();
    final query = _query.trim().toLowerCase();
    final visible = query.isEmpty
        ? entries
        : entries
              .where((entry) => entry.matches(query))
              .toList(growable: false);

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.navSettings)),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.md,
          AppSpacing.xl,
          AppSpacing.xxxl,
        ),
        children: [
          SettingsSearchField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
            onClear: _clearSearch,
            showClear: _query.isNotEmpty,
          ),
          const SizedBox(height: AppSpacing.xl),
          if (visible.isEmpty)
            const _NoSettingsFound()
          else
            for (final area in _SettingsArea.values)
              if (visible.any((entry) => entry.area == area)) ...[
                AppReveal(
                  offset: 8,
                  child: SettingsSection(
                    title: area.title,
                    children: [
                      for (final entry in visible)
                        if (entry.area == area) entry.child,
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
              ],
        ],
      ),
    );
  }

  List<_SettingEntry> _buildEntries() {
    final themeMode = ref.watch(themeModeControllerProvider);
    final textScale = ref.watch(textScaleControllerProvider);
    final permissionMode = ref.watch(permissionModeControllerProvider);
    final themeController = ref.read(themeModeControllerProvider.notifier);
    final textScaleController = ref.read(textScaleControllerProvider.notifier);
    final permissionController = ref.read(
      permissionModeControllerProvider.notifier,
    );

    final canSpeakMessage = ref.watch(canSpeakMessageProvider).value ?? false;
    final sendsSpokenMessages =
        ref.watch(voiceCommandControllerProvider).value ?? false;
    final voiceController = ref.read(voiceCommandControllerProvider.notifier);
    final showManualInputButtons =
        ref.watch(manualInputButtonsControllerProvider).value ?? false;
    final manualInputController = ref.read(
      manualInputButtonsControllerProvider.notifier,
    );

    return [
      _SettingEntry(
        area: _SettingsArea.appearance,
        keywords: 'theme mode appearance system light dark',
        child: ThemeModeSetting(
          mode: themeMode,
          onChanged: themeController.setMode,
        ),
      ),
      _SettingEntry(
        area: _SettingsArea.appearance,
        keywords: 'text size font scale readability appearance',
        child: TextSizeSetting(
          scale: textScale,
          onPreview: textScaleController.previewScale,
          onCommit: textScaleController.commitScale,
        ),
      ),
      _SettingEntry(
        area: _SettingsArea.tools,
        keywords: 'currency money exchange rate conversion finances',
        child: const CurrencySetting(),
      ),
      _SettingEntry(
        area: _SettingsArea.tools,
        keywords: 'task history finished agent work tools',
        child: SettingsRow(
          icon: Symbols.history_rounded,
          title: AppStrings.taskHistory,
          onTap: _openHistory,
        ),
      ),
      _SettingEntry(
        area: _SettingsArea.tools,
        keywords: 'manual input buttons add fab quick create show hide',
        child: SettingsRow(
          key: const ValueKey('settings-manual-input-row'),
          icon: Symbols.add_box_rounded,
          title: AppStrings.manualInputTitle,
          subtitle: AppStrings.manualInputSubtitle,
          trailing: Switch(
            key: const ValueKey('settings-manual-input-switch'),
            value: showManualInputButtons,
            onChanged: manualInputController.setEnabled,
          ),
          onTap: () =>
              manualInputController.setEnabled(!showManualInputButtons),
        ),
      ),
      if (canSpeakMessage)
        _SettingEntry(
          area: _SettingsArea.tools,
          keywords: 'voice command speak spoken microphone send message',
          child: SettingsRow(
            icon: Symbols.mic_rounded,
            title: AppStrings.voiceCommandsTitle,
            subtitle: AppStrings.voiceCommandsSubtitle,
            trailing: Switch(
              value: sendsSpokenMessages,
              onChanged: voiceController.setEnabled,
            ),
            onTap: () => voiceController.setEnabled(!sendsSpokenMessages),
          ),
        ),
      _SettingEntry(
        area: _SettingsArea.data,
        keywords:
            'your data backup backups save copy storage trash deleted restore',
        child: SettingsRow(
          icon: Symbols.database_rounded,
          title: AppStrings.yourDataTitle,
          subtitle: AppStrings.yourDataSubtitle,
          onTap: _openYourData,
        ),
      ),
      _SettingEntry(
        area: _SettingsArea.permissions,
        keywords: 'permission preset tools ask every time sensitive auto',
        child: permissionMode.when(
          data: (mode) => PermissionPresetSetting(
            preset: PermissionPreset.fromMode(mode),
            onChanged: (preset) => permissionController.setMode(preset.mode),
          ),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.md),
            child: AppSkeleton(
              label: 'Loading permissions',
              child: SkeletonLines(count: 3),
            ),
          ),
          error: (_, _) => SettingsRow(
            icon: Symbols.gpp_bad_rounded,
            title: 'Permissions could not be loaded',
            subtitle: 'Nothing was changed. Tap to try again.',
            onTap: () => ref.invalidate(permissionModeControllerProvider),
          ),
        ),
      ),
      _SettingEntry(
        area: _SettingsArea.about,
        keywords: 'about app information version',
        child: SettingsRow(
          icon: Symbols.info_rounded,
          title: AppStrings.aboutRowTitle,
          onTap: _openAbout,
        ),
      ),
      _SettingEntry(
        area: _SettingsArea.about,
        keywords: 'terms conditions legal agreement policy privacy',
        child: SettingsRow(
          icon: Symbols.gavel_rounded,
          title: AppStrings.termsRowTitle,
          onTap: _openTerms,
        ),
      ),
    ];
  }
}

/// The order in which settings areas appear on the page.
enum _SettingsArea {
  appearance(AppStrings.appearanceSection),
  tools(AppStrings.toolsSection),
  permissions(AppStrings.permissionsSection),
  data(AppStrings.dataSection),
  about(AppStrings.aboutSection);

  const _SettingsArea(this.title);

  final String title;
}

class _SettingEntry {
  const _SettingEntry({
    required this.area,
    required this.keywords,
    required this.child,
  });

  final _SettingsArea area;

  /// Lower-case words that identify this setting for the search field.
  final String keywords;

  final Widget child;

  bool matches(String query) => keywords.contains(query);
}

class _NoSettingsFound extends StatelessWidget {
  const _NoSettingsFound();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      key: const ValueKey('settings-search-empty'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Column(
        children: [
          Icon(
            Symbols.search_off_rounded,
            size: AppSizes.iconXl,
            color: colors.onSurfaceVariant.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            AppStrings.settingsSearchEmptyTitle,
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            AppStrings.settingsSearchEmptyMessage,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
