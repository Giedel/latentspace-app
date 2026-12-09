import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/constants/app_constants.dart';
import 'package:latentspace/core/constants/app_strings.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers/test_database.dart';

void main() {
  testWidgets('LatentSpace shell smoke test shows dashboard and navigation',
      (WidgetTester tester) async {
    final database = createTestDatabase();
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const LatentSpaceApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.appTitle), findsWidgets);
    expect(find.text(AppStrings.startAgentTask), findsOneWidget);
    expect(find.text(AppStrings.navHome), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
