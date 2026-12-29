import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/agent/models/cancellation_report.dart';
import 'package:latentspace/features/chat/widgets/cancellation_report_section.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const report = CancellationReport(
    tone: CancellationReportTone.warning,
    headline: 'Task cancelled',
    lines: ['2 actions were undone.', 'The task was kept for recovery.'],
    messageText: 'Task cancelled. 2 actions were undone.',
  );

  Widget wrap(CancellationReport report) {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: CancellationReportSection(report: report)),
    );
  }

  testWidgets('renders the cancellation report for a cancelled session', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(report));

    expect(find.text('Task cancelled'), findsOneWidget);
    expect(find.text('2 actions were undone.'), findsOneWidget);
    expect(find.text('The task was kept for recovery.'), findsOneWidget);
  });

  testWidgets('renders report lines verbatim without a raw detail code', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        const CancellationReport(
          tone: CancellationReportTone.problem,
          headline: 'Task cancelled',
          lines: ['The cleanup result could not be confirmed.'],
          messageText:
              'Task cancelled. The cleanup result could not be '
              'confirmed.',
        ),
      ),
    );

    expect(
      find.text('The cleanup result could not be confirmed.'),
      findsOneWidget,
    );
    expect(find.textContaining('preservedForRecovery'), findsNothing);
    expect(find.textContaining('blocking_journal_entries'), findsNothing);
  });
}
