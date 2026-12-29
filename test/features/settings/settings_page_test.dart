import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/agent/agent_status.dart';
import 'package:latentspace/core/constants/app_constants.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/core/speech/voice_pack.dart';
import 'package:latentspace/core/speech/voice_pack_service.dart';
import 'package:latentspace/features/settings/controllers/voice_command_controller.dart';
import 'package:latentspace/features/settings/models/permission_preset.dart';
import 'package:latentspace/features/settings/pages/about_page.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:latentspace/shared/widgets/app_surface.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_speech_service.dart';
import '../../helpers/fake_voice_pack_service.dart';
import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester, [Size size = const Size(520, 1200)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<ProviderContainer> _pumpSettings(
  WidgetTester tester, {
  FakeSpeechService? speech,
  FakeVoicePackService? packs,
  Map<String, String> settings = const {},
}) async {
  final database = createTestDatabase();
  addTearDown(database.close);
  for (final MapEntry(:key, :value) in settings.entries) {
    await SettingsRepository(database.settingsDao).setString(key, value);
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        if (speech != null) speechServiceProvider.overrideWithValue(speech),
        if (packs != null) voicePackServiceProvider.overrideWithValue(packs),
      ],
      child: const MaterialApp(home: SettingsPage()),
    ),
  );
  await tester.pumpAndSettle();

  return ProviderScope.containerOf(tester.element(find.byType(SettingsPage)));
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byKey(const ValueKey('settings-search')), query);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('settings do not show the AI runtime test entry', (tester) async {
    _useSurface(tester);
    await _pumpSettings(tester);

    expect(find.text('AI Runtime Test'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('voice commands are off until switched on, and stay on', (
    tester,
  ) async {
    _useSurface(tester);
    final container = await _pumpSettings(tester, speech: FakeSpeechService());
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    await tester.tap(find.text(AppStrings.voiceCommandsTitle));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(
      await container
          .read(settingsRepositoryProvider)
          .getBool(VoiceCommandController.settingKey),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('no voice setting on a device that cannot listen', (
    tester,
  ) async {
    _useSurface(tester);
    await _pumpSettings(tester, speech: FakeSpeechService(listens: false));

    expect(find.text(AppStrings.voiceCommandsTitle), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('says which voice is used where the chosen one is slow', (
    tester,
  ) async {
    _useSurface(tester);
    final pack = voicePacks.first;
    await _pumpSettings(
      tester,
      speech: FakeSpeechService()
        ..hasNaturalVoices = true
        ..isFastEnough = false,
      packs: FakeVoicePackService()
        ..set(pack, const VoicePackState(VoicePackStatus.installed)),
      settings: {assistantVoiceKey: '${pack.file}/freya'},
    );
    expect(
      find.text('Your phone’s voice, because Freya is slow here'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('search filters settings by name across sections', (
    tester,
  ) async {
    _useSurface(tester);
    await _pumpSettings(tester);

    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);
    expect(find.text(AppStrings.taskHistory), findsOneWidget);
    expect(find.text(AppStrings.permissionPresetLabel), findsOneWidget);
    expect(find.text(AppStrings.aboutRowTitle), findsOneWidget);

    await _search(tester, 'permission');

    expect(find.text(AppStrings.permissionPresetLabel), findsOneWidget);
    expect(find.text(AppStrings.themeModeLabel), findsNothing);
    expect(find.text(AppStrings.taskHistory), findsNothing);
    expect(find.text(AppStrings.aboutRowTitle), findsNothing);
    // Section headings stay visible only for the sections that still match.
    expect(find.text(AppStrings.permissionsSection), findsOneWidget);
    expect(find.text(AppStrings.appearanceSection), findsNothing);
    expect(find.byKey(const ValueKey('settings-search-clear')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-search-clear')));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);
    expect(find.text(AppStrings.taskHistory), findsOneWidget);
    expect(find.text(AppStrings.aboutRowTitle), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-search-clear')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('search shows a clean empty state', (tester) async {
    _useSurface(tester);
    await _pumpSettings(tester);

    await _search(tester, 'zzz-no-such-setting');

    expect(find.byKey(const ValueKey('settings-search-empty')), findsOneWidget);
    expect(find.text(AppStrings.settingsSearchEmptyTitle), findsOneWidget);
    expect(find.text(AppStrings.settingsSearchEmptyMessage), findsOneWidget);
    expect(find.text(AppStrings.themeModeLabel), findsNothing);

    await tester.tap(find.byKey(const ValueKey('settings-search-clear')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-search-empty')), findsNothing);
    expect(find.text(AppStrings.themeModeLabel), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('About row opens a dedicated About page', (tester) async {
    _useSurface(tester);
    await _pumpSettings(tester);

    await tester.tap(find.text(AppStrings.aboutRowTitle));
    await tester.pumpAndSettle();

    expect(find.byType(AboutPage), findsOneWidget);
    expect(find.text(AppConstants.appTitle), findsOneWidget);
    expect(find.text(AppConstants.appTagline), findsOneWidget);
    expect(find.text(AppStrings.aboutDescription), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings stay flat without card outlines', (tester) async {
    _useSurface(tester);
    await _pumpSettings(tester);

    expect(find.byType(AppSurface), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings wrap at a narrow width without overflow', (
    tester,
  ) async {
    _useSurface(tester, const Size(320, 900));
    await _pumpSettings(tester);

    expect(tester.takeException(), isNull);

    final dropdownFinder = find.byKey(
      const ValueKey('permission-preset-dropdown'),
    );
    await tester.ensureVisible(dropdownFinder);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.permissionPresetLabel), findsOneWidget);
    expect(dropdownFinder, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('permission preset dropdown persists the runtime mode', (
    tester,
  ) async {
    _useSurface(tester);
    final container = await _pumpSettings(tester);
    final repository = container.read(settingsRepositoryProvider);
    final dropdownFinder = find.byKey(
      const ValueKey('permission-preset-dropdown'),
    );
    final triggerFinder = find.byKey(
      const ValueKey('permission-preset-trigger'),
    );

    await tester.ensureVisible(triggerFinder);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: dropdownFinder,
        matching: find.text(PermissionPreset.askBeforeSensitive.shortLabel),
      ),
      findsOneWidget,
    );
    expect(
      await repository.getPermissionPromptMode(),
      PermissionPromptMode.askDestructive,
    );

    await tester.tap(triggerFinder);
    await tester.pumpAndSettle();

    expect(find.text(PermissionPreset.askBeforeSensitive.label), findsWidgets);
    expect(find.text(PermissionPreset.auto.label), findsOneWidget);

    await tester.tap(find.text(PermissionPreset.auto.label));
    await tester.pumpAndSettle();

    expect(
      await repository.getPermissionPromptMode(),
      PermissionPromptMode.neverAsk,
    );
    expect(
      find.descendant(
        of: dropdownFinder,
        matching: find.text(PermissionPreset.auto.shortLabel),
      ),
      findsOneWidget,
    );
    expect(find.text(PermissionPreset.auto.description), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the preset trigger opens a two-line picker', (tester) async {
    _useSurface(tester);
    await _pumpSettings(tester);

    // The old bulky dropdown button is gone; a fixed-width trigger shows the
    // active value instead.
    expect(find.byType(DropdownButton<PermissionPreset>), findsNothing);

    final dropdownFinder = find.byKey(
      const ValueKey('permission-preset-dropdown'),
    );
    expect(
      find.descendant(
        of: dropdownFinder,
        matching: find.text(PermissionPreset.askBeforeSensitive.shortLabel),
      ),
      findsOneWidget,
    );
    expect(
      find.text(PermissionPreset.askBeforeSensitive.description),
      findsOneWidget,
    );

    await tester.ensureVisible(dropdownFinder);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('permission-preset-trigger')));
    await tester.pumpAndSettle();

    expect(find.byType(MenuItemButton), findsNWidgets(2));
    expect(
      find.text(PermissionPreset.askBeforeSensitive.label),
      findsOneWidget,
    );
    expect(find.text(PermissionPreset.auto.label), findsOneWidget);
    // Each item carries its short subtext.
    expect(find.text(PermissionPreset.auto.description), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
