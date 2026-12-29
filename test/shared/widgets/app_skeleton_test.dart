import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/shared/widgets/app_skeleton.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, {bool still = false}) =>
      tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: const Scaffold(
              body: SkeletonList(leading: true, label: 'Loading notes'),
            ),
          ),
        ),
      );

  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.descendant(
          of: find.byType(AppSkeleton),
          matching: find.byType(FadeTransition),
        ),
      )
      .opacity
      .value;

  testWidgets('breathes while content loads', (tester) async {
    await pump(tester);
    final start = opacity(tester);
    await tester.pump(const Duration(milliseconds: 600));

    expect(opacity(tester), lessThan(start));
  });

  testWidgets('stays still when animations are off', (tester) async {
    await pump(tester, still: true);
    await tester.pumpAndSettle();

    expect(opacity(tester), 1);
  });

  testWidgets('is announced once', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);

    expect(find.bySemanticsLabel('Loading notes'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(AppSkeleton)),
      matchesSemantics(label: 'Loading notes', isLiveRegion: true),
    );
    semantics.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('golden in ${brightness.name}', (tester) async {
      await pumpGolden(
        tester,
        const SkeletonList(count: 3, leading: true),
        size: const Size(420, 300),
        brightness: brightness,
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/skeleton_${brightness.name}.png'),
      );
    });
  }
}
