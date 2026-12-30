import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/home/pages/home_page.dart';
import 'package:material_ui/material_ui.dart';

final Finder _homeList = find
    .descendant(of: find.byType(HomePage), matching: find.byType(Scrollable))
    .first;

/// Scrolls Home down to [target], which hides the navigation bar on a phone,
/// and taps it.
Future<void> tapOnHome(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 200, scrollable: _homeList);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Scrolls Home up a little, which brings the navigation bar back.
Future<void> showNavigationOnHome(WidgetTester tester) async {
  await tester.drag(_homeList, const Offset(0, 200));
  await tester.pumpAndSettle();
}
