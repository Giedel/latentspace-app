import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/features/export/providers/export_providers.dart';
import 'package:latentspace/features/export/widgets/export_card.dart';
import 'package:material_ui/material_ui.dart';

class _FakeExportController extends ExportController {
  final List<bool> requests = [];
  ExportStatus outcome = ExportStatus.saved;

  @override
  Future<void> run({required bool includePrivateMemories}) async {
    requests.add(includePrivateMemories);
    state = ExportStatus.running;
    state = outcome;
  }
}

void main() {
  late _FakeExportController controller;

  setUp(() => controller = _FakeExportController());

  Future<void> openDialog(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [exportControllerProvider.overrideWith(() => controller)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: ExportCard()),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('export-data')));
    await tester.pumpAndSettle();
  }

  final confirm = find.byKey(const ValueKey('export-confirm'));

  testWidgets('warns about the file and leaves private memories out', (
    tester,
  ) async {
    await openDialog(tester);
    expect(find.textContaining('not encrypted'), findsOneWidget);

    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(controller.requests, [false]);
    expect(find.text('Export saved'), findsOneWidget);
  });

  testWidgets('includes private memories when asked', (tester) async {
    await openDialog(tester);
    await tester.tap(find.byKey(const ValueKey('export-private')));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(controller.requests, [true]);
  });

  testWidgets('cancelling exports nothing', (tester) async {
    await openDialog(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(controller.requests, isEmpty);
  });

  testWidgets('a failure says that the data is unchanged', (tester) async {
    controller.outcome = ExportStatus.failed;
    await openDialog(tester);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(find.textContaining('Your data was not changed'), findsOneWidget);
  });

  testWidgets('fits large text', (tester) async {
    await openDialog(tester, textScale: 2);

    expect(tester.takeException(), isNull);
  });
}
