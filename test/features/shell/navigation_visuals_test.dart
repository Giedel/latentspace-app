import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/theme/app_tokens.dart';
import 'package:latentspace/features/shell/models/shell_destination.dart';
import 'package:latentspace/features/shell/widgets/app_navigation_rail.dart';
import 'package:latentspace/shared/widgets/app_rounded_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void _useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

Finder _item(ShellDestination destination) =>
    find.byKey(ValueKey('nav-${destination.name}'));

AppRoundedIcon _iconOf(WidgetTester tester, ShellDestination destination) {
  return tester.widget<AppRoundedIcon>(
    find.descendant(
      of: _item(destination),
      matching: find.byType(AppRoundedIcon),
    ),
  );
}

double _iconScale(WidgetTester tester, ShellDestination destination) {
  return tester
      .widget<AnimatedScale>(
        find.descendant(
          of: _item(destination),
          matching: find.byType(AnimatedScale),
        ),
      )
      .scale;
}

BoxDecoration _indicatorOf(WidgetTester tester, ShellDestination destination) {
  return tester
          .widget<AnimatedContainer>(
            find.descendant(
              of: _item(destination),
              matching: find.byType(AnimatedContainer),
            ),
          )
          .decoration!
      as BoxDecoration;
}

Future<void> _pumpApp(WidgetTester tester, {Brightness? brightness}) async {
  final database = createTestDatabase();
  addTearDown(database.close);
  if (brightness != null) {
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
      child: const LatentSpaceApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('only the selected destination uses the filled rounded glyph', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    expect(_iconOf(tester, ShellDestination.home).filled, isTrue);
    for (final destination in ShellDestination.values.skip(1)) {
      expect(_iconOf(tester, destination).filled, isFalse);
    }

    await tester.tap(_item(ShellDestination.planner));
    await tester.pumpAndSettle();

    expect(_iconOf(tester, ShellDestination.planner).filled, isTrue);
    expect(_iconOf(tester, ShellDestination.home).filled, isFalse);

    await _disposeApp(tester);
  });

  testWidgets('every destination icon comes from the rounded font', (
    tester,
  ) async {
    for (final destination in ShellDestination.values) {
      expect(destination.icon.fontFamily, 'MaterialSymbolsRounded');
      expect(destination.icon.fontPackage, 'material_symbols_icons');
    }
    expect(ShellDestination.home.icon, Symbols.home_rounded);
    expect(ShellDestination.planner.icon, Symbols.calendar_month_rounded);
    expect(ShellDestination.library.icon, Symbols.folder_rounded);
    expect(
      ShellDestination.finances.icon,
      Symbols.account_balance_wallet_rounded,
    );
  });

  testWidgets('compact active background fills the whole navigation item', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    final itemSize = tester.getSize(_item(ShellDestination.home));
    final indicatorSize = tester.getSize(
      find.descendant(
        of: _item(ShellDestination.home),
        matching: find.byType(AnimatedContainer),
      ),
    );

    // The pill owns the full item width; its vertical padding lives outside.
    expect(indicatorSize.width, itemSize.width);
    expect(indicatorSize.height, itemSize.height);

    final decoration = _indicatorOf(tester, ShellDestination.home);
    final radius = decoration.borderRadius! as BorderRadius;
    expect(radius.topLeft.x, greaterThanOrEqualTo(itemSize.height / 2));

    final widths = {
      for (final destination in ShellDestination.values)
        tester.getSize(_item(destination)).width,
    };
    expect(widths, hasLength(1), reason: 'destinations keep equal widths');

    await _disposeApp(tester);
  });

  testWidgets('active background keeps balanced space from the bar edges', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    final bar = tester.getRect(find.byKey(const ValueKey('navigation-bar')));

    double leftGapFor(ShellDestination destination) =>
        tester.getRect(_item(destination)).left - bar.left;
    double rightGapFor(ShellDestination destination) =>
        bar.right - tester.getRect(_item(destination)).right;

    final leftGap = leftGapFor(ShellDestination.home);
    final rightGap = rightGapFor(ShellDestination.finances);

    expect(leftGap, AppSpacing.sm);
    expect(rightGap, leftGap, reason: 'outer spacing stays balanced');
    expect(leftGap, greaterThan(0.0));

    // Switching destination never moves the first or last item.
    await tester.tap(_item(ShellDestination.finances));
    await tester.pumpAndSettle();
    expect(leftGapFor(ShellDestination.home), leftGap);
    expect(rightGapFor(ShellDestination.finances), rightGap);

    await _disposeApp(tester);
  });

  testWidgets('navigation icons do not animate between destinations', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    final item = _item(ShellDestination.home);
    final icon = find.descendant(
      of: item,
      matching: find.byType(AppRoundedIcon),
    );
    expect(
      find.descendant(
        of: icon,
        matching: find.byType(AnimatedDefaultTextStyle),
      ),
      findsNothing,
      reason: 'navigation icons never morph or fade',
    );

    // Only the background keeps its transition.
    final background = tester.widget<AnimatedContainer>(
      find.descendant(of: item, matching: find.byType(AnimatedContainer)),
    );
    expect(background.duration, greaterThan(Duration.zero));

    // The icon switches state on the very next frame and keeps its size.
    await tester.tap(_item(ShellDestination.planner));
    await tester.pump();
    expect(_iconOf(tester, ShellDestination.planner).filled, isTrue);
    expect(_iconOf(tester, ShellDestination.home).filled, isFalse);
    expect(_iconScale(tester, ShellDestination.planner), 1);
    expect(_iconScale(tester, ShellDestination.home), 1);

    await _disposeApp(tester);
  });

  testWidgets('navigation items keep hover and press feedback', (tester) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester);

    final planner = _item(ShellDestination.planner);
    expect(_iconScale(tester, ShellDestination.planner), 1);
    final restColor = _indicatorOf(tester, ShellDestination.planner).color;

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(planner));
    await tester.pumpAndSettle();

    // Hover: the icon grows slightly and the item shows a tinted background.
    expect(_iconScale(tester, ShellDestination.planner), greaterThan(1));
    expect(
      _indicatorOf(tester, ShellDestination.planner).color,
      isNot(restColor),
    );

    // Press: the icon compresses and the background strengthens.
    final hoverColor = _indicatorOf(tester, ShellDestination.planner).color;
    final press = await tester.startGesture(tester.getCenter(planner));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_iconScale(tester, ShellDestination.planner), lessThan(1));
    expect(
      _indicatorOf(tester, ShellDestination.planner).color,
      isNot(hoverColor),
    );

    await press.up();
    await tester.pumpAndSettle();

    // Releasing completes the tap: Planner becomes selected, its icon is
    // filled, and the pointer still hovers it.
    expect(_iconOf(tester, ShellDestination.planner).filled, isTrue);
    expect(_iconOf(tester, ShellDestination.home).filled, isFalse);
    expect(_iconScale(tester, ShellDestination.home), 1);
    expect(_iconScale(tester, ShellDestination.planner), greaterThan(1));
    expect(
      _indicatorOf(tester, ShellDestination.planner).color,
      isNot(hoverColor),
    );

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_iconScale(tester, ShellDestination.planner), 1);

    await _disposeApp(tester);
  });

  testWidgets('rail active background fills the whole destination', (
    tester,
  ) async {
    _useSurface(tester, const Size(1100, 900));
    await _pumpApp(tester);

    expect(find.byType(AppNavigationRail), findsOneWidget);

    final itemSize = tester.getSize(_item(ShellDestination.home));
    final indicatorSize = tester.getSize(
      find.descendant(
        of: _item(ShellDestination.home),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(indicatorSize.width, itemSize.width);
    expect(indicatorSize.height, itemSize.height);
    expect(itemSize.width, AppSizes.navigationRailWidth - 8);

    // The pill is fully rounded and never reaches into the next destination.
    final pill = tester.getRect(_item(ShellDestination.home));
    final next = tester.getRect(_item(ShellDestination.planner));
    expect(pill.bottom, lessThanOrEqualTo(next.top));
    expect(pill.width, next.width);

    await tester.tap(_item(ShellDestination.library));
    await tester.pumpAndSettle();

    expect(_iconOf(tester, ShellDestination.library).filled, isTrue);
    expect(_iconOf(tester, ShellDestination.home).filled, isFalse);

    await _disposeApp(tester);
  });

  testWidgets('the indicator keeps following the theme in dark mode', (
    tester,
  ) async {
    _useSurface(tester, const Size(420, 900));
    await _pumpApp(tester, brightness: Brightness.dark);

    final context = tester.element(_item(ShellDestination.home));
    final colors = Theme.of(context).colorScheme;
    final decoration = _indicatorOf(tester, ShellDestination.home);

    expect(Theme.of(context).brightness, Brightness.dark);
    expect(decoration.color, isNotNull);
    expect(decoration.color!.r, closeTo(colors.primary.r, 0.001));
    expect(decoration.color!.g, closeTo(colors.primary.g, 0.001));
    expect(decoration.color!.b, closeTo(colors.primary.b, 0.001));

    await _disposeApp(tester);
  });
}
