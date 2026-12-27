import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';
import 'package:latentspace/features/model_installation/pages/model_installation_gate.dart';

void main() {
  testWidgets('shows actual download progress without management controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ModelInstallationPage(
          state: ModelLifecycleState(
            phase: ModelLifecyclePhase.downloading,
            downloadedBytes: 1250000000,
            totalBytes: 2481831936,
            downloadStatus: 'running',
          ),
        ),
      ),
    );

    expect(find.text('Downloading the required model'), findsOneWidget);
    expect(find.text('Downloading now'), findsOneWidget);
    expect(find.text('1.25 GB / 2.48 GB'), findsOneWidget);
    expect(find.textContaining('Cancel'), findsNothing);
    expect(find.textContaining('Pause'), findsNothing);
    expect(find.textContaining('Import'), findsNothing);
    expect(find.textContaining('Choose'), findsNothing);
  });

  testWidgets('shows a retry action after download failure', (tester) async {
    var retryCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ModelInstallationPage(
          state: const ModelLifecycleState(
            phase: ModelLifecyclePhase.downloadFailed,
          ),
          onRetry: () => retryCount++,
        ),
      ),
    );

    expect(find.text('Download interrupted'), findsOneWidget);
    expect(
      find.text('Check your internet connection, then try the download again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry installation'));
    expect(retryCount, 1);
  });
}
