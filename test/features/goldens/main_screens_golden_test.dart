import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/features/finances/providers/finance_providers.dart';
import 'package:latentspace/features/home/providers/home_clock_provider.dart';
import 'package:latentspace/features/planner/providers/planner_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';
import '../../helpers/ready_app.dart';
import '../../helpers/sample_data.dart';
import '../../helpers/test_database.dart';

/// The four main screens, on a phone and a tablet, in light and dark.
///
/// After an intended change, run this file with `--update-goldens` and look at
/// every image before committing it.
void main() {
  for (final brightness in Brightness.values) {
    for (final (device, size) in [
      ('phone', const Size(420, 900)),
      ('tablet', const Size(1100, 800)),
    ]) {
      testWidgets('main screens on a $device, ${brightness.name}', (
        tester,
      ) async {
        await tester.runAsync(loadGoldenFonts);
        useGoldenSurface(tester, size);
        tester.platformDispatcher
          ..platformBrightnessTestValue = brightness
          ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
            disableAnimations: true,
          );
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final database = createTestDatabase();
        addTearDown(database.close);
        await seedSampleData(database);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...readyAppOverrides(database),
              homeClockProvider.overrideWithValue(() => sampleNow),
              plannerClockProvider.overrideWithValue(() => sampleNow),
              financeClockProvider.overrideWithValue(() => sampleNow),
            ],
            child: const LatentSpaceApp(),
          ),
        );
        // Without animations nothing else runs the clock past the time zone
        // lookup, which has no platform to answer it here and times out.
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        for (final page in ['home', 'library', 'planner', 'finances']) {
          await tester.tap(find.byKey(ValueKey('nav-$page')));
          await tester.pumpAndSettle();
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'images/${page}_${device}_${brightness.name}.png',
            ),
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      });
    }
  }
}
