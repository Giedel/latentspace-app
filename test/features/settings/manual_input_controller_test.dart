import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/constants/preference_keys.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/home/widgets/quick_add_row.dart';
import 'package:latentspace/features/settings/controllers/manual_input_controller.dart';
import 'package:latentspace/features/settings/pages/settings_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  test('defaults to false and persists changes', () async {
    final db = createTestDatabase();
    addTearDown(db.close);

    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    expect(
      await container.read(manualInputButtonsControllerProvider.future),
      isFalse,
    );

    await container
        .read(manualInputButtonsControllerProvider.notifier)
        .setEnabled(true);

    expect(
      await container
          .read(settingsRepositoryProvider)
          .getBool(PreferenceKeys.showManualInputButtons),
      isTrue,
    );
    expect(
      container.read(manualInputButtonsControllerProvider).value,
      isTrue,
    );
  });

  testWidgets('QuickAddRow is hidden when disabled and shown when enabled', (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);

    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: QuickAddRow()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Event'), findsNothing);

    await tester.runAsync(
      () => container
          .read(manualInputButtonsControllerProvider.notifier)
          .setEnabled(true),
    );
    await tester.pump();
    expect(find.text('Event'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
  });

  testWidgets('SettingsPage shows manual input toggle disabled by default', (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sw = tester.widget<Switch>(
      find.byKey(const ValueKey('settings-manual-input-switch')),
    );
    expect(sw.value, isFalse);
  });
}
