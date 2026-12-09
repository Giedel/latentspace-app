import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/constants/preference_keys.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/preferences/app_preferences.dart';
import 'package:latentspace/features/settings/controllers/text_scale_controller.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/counting_settings_repository.dart';
import '../../helpers/test_database.dart';

void main() {
  testWidgets('slider previews live and writes only when the drag ends',
      (tester) async {
    final database = createTestDatabase();
    addTearDown(database.close);
    final repository = CountingSettingsRepository(database.settingsDao);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SettingsPage())),
      ),
    );
    await tester.pumpAndSettle();

    final sliderFinder = find.byType(Slider);
    expect(sliderFinder, findsOneWidget);
    expect(container.read(textScaleControllerProvider), 1.0);
    expect(repository.writes, 0);

    final gesture = await tester.startGesture(tester.getCenter(sliderFinder));
    await tester.pump();
    await gesture.moveBy(const Offset(50, 0));
    await tester.pump();

    final firstPreview = container.read(textScaleControllerProvider);
    expect(firstPreview, greaterThan(1.0));
    expect(repository.writes, 0);

    await gesture.moveBy(const Offset(50, 0));
    await tester.pump();

    final finalPreview = container.read(textScaleControllerProvider);
    expect(finalPreview, greaterThanOrEqualTo(firstPreview));
    expect(repository.writes, 0);

    await gesture.up();
    await tester.pumpAndSettle();

    expect(repository.writes, 1);
    expect(container.read(textScaleControllerProvider), finalPreview);
    expect(
      await repository.getString(PreferenceKeys.textScale),
      finalPreview.toStringAsFixed(2),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings shows the persisted value after reload', (tester) async {
    final database = createTestDatabase();
    addTearDown(database.close);
    final repository = CountingSettingsRepository(database.settingsDao);
    await repository.setString(PreferenceKeys.textScale, '1.30');
    repository.writes = 0;
    repository.written.clear();
    final preferences = await AppPreferences.load(repository);

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsRepositoryProvider.overrideWithValue(repository),
        textScaleControllerProvider.overrideWith(
          () => TextScaleController(initial: preferences.textScale),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SettingsPage())),
      ),
    );
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.value, 1.3);
    expect(find.text('130%'), findsOneWidget);
    expect(repository.writes, 0);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
