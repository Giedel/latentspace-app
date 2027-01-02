import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/constants/preference_keys.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/legal/terms_content.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/legal/pages/terms_page.dart';
import 'package:latentspace/features/legal/providers/terms_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  testWidgets('read-only TermsPage hides acceptance controls', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const TermsPage(),
        ),
      ),
    );

    expect(find.text(TermsContent.title), findsWidgets);
    expect(find.byKey(const ValueKey('terms-accept-checkbox')), findsNothing);
    expect(find.byKey(const ValueKey('terms-accept-button')), findsNothing);
  });

  testWidgets('acceptance gate enables button after check and persists version', (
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
          home: const TermsPage(requireAcceptance: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final buttonBefore = tester.widget<FilledButton>(
      find.byKey(const ValueKey('terms-accept-button')),
    );
    expect(buttonBefore.onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('terms-accept-checkbox')));
    await tester.pumpAndSettle();

    final buttonAfter = tester.widget<FilledButton>(
      find.byKey(const ValueKey('terms-accept-button')),
    );
    expect(buttonAfter.onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('terms-accept-button')));
    await tester.pump();

    final stored = await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return container
          .read(settingsRepositoryProvider)
          .getString(PreferenceKeys.termsAcceptedVersion);
    });
    await tester.pump();
    expect(stored, TermsContent.currentVersion);
    expect(container.read(termsAcceptanceControllerProvider).value, isTrue);
  });

  test('older persisted terms version requires re-acceptance', () async {
    final db = createTestDatabase();
    addTearDown(db.close);

    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    await container
        .read(settingsRepositoryProvider)
        .setString(PreferenceKeys.termsAcceptedVersion, '0.0.1');

    final accepted = await container.read(
      termsAcceptanceControllerProvider.future,
    );
    expect(accepted, isFalse);
  });
}
