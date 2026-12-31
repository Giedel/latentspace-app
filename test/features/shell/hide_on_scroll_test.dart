import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/features/library/widgets/note_tile.dart';
import 'package:latentspace/features/shell/controllers/shell_navigation_controller.dart';
import 'package:latentspace/features/shell/models/shell_destination.dart';
import 'package:latentspace/features/shell/widgets/app_navigation_rail.dart';
import 'package:latentspace/features/shell/widgets/floating_navigation_bar.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/ready_app.dart';
import '../../helpers/test_database.dart';

const _bar = ValueKey('navigation-bar');
const _notes = 20;

/// Opens the notes list with more notes than fit on a phone.
Future<void> _pumpNotes(
  WidgetTester tester, {
  int notes = _notes,
  Size size = const Size(420, 900),
  FakeAccessibilityFeatures? accessibility,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (accessibility != null) {
    tester.platformDispatcher.accessibilityFeaturesTestValue = accessibility;
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final database = createTestDatabase();
  addTearDown(database.close);
  for (var index = 0; index < notes; index++) {
    final at = DateTime(2025, 11, 12).subtract(Duration(days: index));
    await database
        .into(database.notes)
        .insert(
          NotesCompanion.insert(
            id: 'note-$index',
            title: 'Note $index',
            content: 'Text of note $index',
            createdAt: at,
            updatedAt: at,
          ),
        );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: readyAppOverrides(database),
      child: const LatentSpaceApp(),
    ),
  );
  // Time zone lookup has no platform to answer it here and times out.
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-notes')));
  await tester.pumpAndSettle();
}

Future<void> _scroll(WidgetTester tester, double by) async {
  final size = tester.view.physicalSize;
  await tester.dragFrom(Offset(size.width / 3, size.height / 2), Offset(0, by));
  await tester.pumpAndSettle();
}

bool _isShown(WidgetTester tester) => tester
    .widget<FloatingNavigationBar>(find.byType(FloatingNavigationBar))
    .visible;

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

void main() {
  testWidgets('scrolling down hides the bar and scrolling up returns it', (
    tester,
  ) async {
    await _pumpNotes(tester);
    expect(_isShown(tester), isTrue);

    await _scroll(tester, -400);
    expect(_isShown(tester), isFalse);
    expect(tester.getRect(find.byKey(_bar)).top, greaterThanOrEqualTo(900));

    await _scroll(tester, 120);
    expect(_isShown(tester), isTrue);
    expect(tester.getRect(find.byKey(_bar)).bottom, lessThan(900));

    await _dispose(tester);
  });

  testWidgets('a page change returns the bar, also from the assistant', (
    tester,
  ) async {
    await _pumpNotes(tester);
    await _scroll(tester, -400);
    expect(_isShown(tester), isFalse);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(FloatingNavigationBar)),
    );
    container
        .read(shellNavigationControllerProvider.notifier)
        .selectTab(ShellDestination.home);
    await tester.pumpAndSettle();
    expect(_isShown(tester), isTrue);

    await _scroll(tester, -400);
    expect(_isShown(tester), isFalse);

    await _dispose(tester);
  });

  testWidgets('the bar returns when a search leaves nothing to scroll', (
    tester,
  ) async {
    await _pumpNotes(tester);
    await _scroll(tester, -400);
    expect(_isShown(tester), isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('library-search')),
      'Note 19',
    );
    await tester.pumpAndSettle();
    expect(find.byType(NoteTile), findsOneWidget);
    expect(_isShown(tester), isTrue);

    await _dispose(tester);
  });

  testWidgets(
    'content passes behind the bar and its last row stays reachable',
    (tester) async {
      await _pumpNotes(tester);
      final bar = tester.getRect(find.byKey(_bar));
      expect(
        tester
            .widgetList<NoteTile>(find.byType(NoteTile))
            .where((tile) => tester.getRect(find.byWidget(tile)).overlaps(bar)),
        isNotEmpty,
      );

      await tester.scrollUntilVisible(
        find.text('Note ${_notes - 1}'),
        300,
        scrollable: find
            .ancestor(
              of: find.byType(NoteTile).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _scroll(tester, -900);
      final last = find.ancestor(
        of: find.text('Note ${_notes - 1}'),
        matching: find.byType(NoteTile),
      );
      expect(tester.getRect(last).bottom, lessThanOrEqualTo(bar.top));

      await _dispose(tester);
    },
  );

  testWidgets('the bar stays with a screen reader', (tester) async {
    await _pumpNotes(
      tester,
      accessibility: const FakeAccessibilityFeatures(
        accessibleNavigation: true,
      ),
    );
    await _scroll(tester, -400);
    expect(_isShown(tester), isTrue);

    await _dispose(tester);
  });

  testWidgets('the bar does not slide when animations are off', (tester) async {
    await _pumpNotes(
      tester,
      accessibility: const FakeAccessibilityFeatures(disableAnimations: true),
    );
    final slide = tester.widget<AnimatedSlide>(
      find.byKey(const ValueKey('navigation-bar-slide')),
    );
    expect(slide.duration, Duration.zero);

    await _dispose(tester);
  });

  testWidgets('the bar is see-through, and solid with high contrast', (
    tester,
  ) async {
    Color glass() => tester
        .widget<ColoredBox>(find.byKey(const ValueKey('navigation-bar-glass')))
        .color;

    await _pumpNotes(tester);
    expect(glass().a, lessThan(0.7));

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    expect(glass().a, 1);

    await _dispose(tester);
  });

  testWidgets('the rail on a wide window ignores scrolling', (tester) async {
    await _pumpNotes(tester, size: const Size(1100, 600));
    await _scroll(tester, -300);
    expect(find.byType(FloatingNavigationBar), findsNothing);
    expect(tester.getRect(find.byType(AppNavigationRail)).left, 0);

    await _dispose(tester);
  });
}
