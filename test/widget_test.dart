import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/app.dart';
import 'package:latentspace/core/constants/app_constants.dart';

void main() {
  testWidgets('LatentSpace smoke test verifying title display',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: LatentSpaceApp(),
      ),
    );

    // Verify that the title LatentSpace appears in the widget tree
    expect(find.text(AppConstants.appTitle), findsWidgets);
    expect(find.text('System Ready'), findsOneWidget);
  });
}
