import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/shared/widgets/two_pane_layout.dart';
import 'package:material_ui/material_ui.dart';

/// A page with a list of two items and an editor that guards its text.
class _Page extends StatefulWidget {
  const _Page({this.isVisible = true});

  final bool isVisible;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final controller = DetailPaneController();
  String? open;

  Future<void> select(String? item) async {
    if (!await controller.canLeave()) return;
    controller.reset();
    setState(() => open = item);
  }

  @override
  Widget build(BuildContext context) {
    return PaneVisibility(
      isVisible: widget.isVisible,
      child: Scaffold(
        body: TwoPaneLayout(
          controller: controller,
          list: ListView(
            children: [
              for (final item in ['one', 'two'])
                ListTile(title: Text('Item $item'), onTap: () => select(item)),
            ],
          ),
          detail: open == null ? null : _Editor(open!, key: ValueKey(open)),
          placeholder: const Text('Nothing selected'),
          onCloseDetail: () {
            controller.reset();
            setState(() => open = null);
          },
        ),
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.name, {super.key});

  final String name;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  /// What the user would answer when asked to discard.
  static bool discard = false;
  static int asked = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    DetailPane.maybeOf(context)!.controller.guard(() async {
      asked++;
      return discard;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: DetailPane.leadingOf(context),
      title: Text('Detail ${widget.name}'),
    ),
    body: TextField(
      onChanged: (text) =>
          DetailPane.maybeOf(context)!.controller.blocksLeaving.value =
              text.isNotEmpty,
    ),
  );
}

void main() {
  setUp(() {
    _EditorState.discard = false;
    _EditorState.asked = 0;
  });

  void resize(WidgetTester tester, double width) {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester,
    double width, {
    Widget page = const _Page(),
  }) async {
    resize(tester, width);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: page),
    );
  }

  final list = find.text('Item one');

  Future<void> openOne(WidgetTester tester) async {
    await tester.tap(list);
    await tester.pumpAndSettle();
  }

  for (final width in [420.0, 700.0]) {
    testWidgets('at $width the detail covers the list', (tester) async {
      await pump(tester, width);
      expect(find.text('Nothing selected'), findsNothing);

      await openOne(tester);
      expect(find.text('Detail one'), findsOneWidget);
      expect(list, findsNothing);
      expect(tester.getSize(find.byType(_Editor)).width, width);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Detail one'), findsNothing);
      expect(list, findsOneWidget);
    });
  }

  testWidgets('at 1100 the detail sits beside the list', (tester) async {
    await pump(tester, 1100);
    expect(find.text('Nothing selected'), findsOneWidget);

    await openOne(tester);
    expect(list, findsOneWidget);
    expect(find.text('Detail one'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing selected'), findsOneWidget);
  });

  testWidgets('resizing keeps the item and the unsaved text', (tester) async {
    await pump(tester, 1100);
    await openOne(tester);
    await tester.enterText(find.byType(TextField), 'draft');

    for (final width in [700.0, 420.0, 1100.0]) {
      resize(tester, width);
      await tester.pumpAndSettle();
      expect(find.text('Detail one'), findsOneWidget, reason: '$width');
      expect(find.text('draft'), findsOneWidget, reason: '$width');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back closes a covering detail before the page', (tester) async {
    await pump(tester, 420);
    await openOne(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Detail one'), findsNothing);
    expect(list, findsOneWidget);
  });

  testWidgets('unsaved text is kept unless discarding is confirmed', (
    tester,
  ) async {
    await pump(tester, 1100);
    await openOne(tester);
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.pump();

    await tester.tap(find.text('Item two'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_EditorState.asked, 2);
    expect(find.text('draft'), findsOneWidget);

    _EditorState.discard = true;
    await tester.tap(find.text('Item two'));
    await tester.pumpAndSettle();
    expect(find.text('Detail two'), findsOneWidget);
    expect(find.text('draft'), findsNothing);
  });

  testWidgets('a hidden page neither covers the others nor handles Back', (
    tester,
  ) async {
    await pump(tester, 420);
    await openOne(tester);

    await pump(tester, 420, page: const _Page(isVisible: false));
    await tester.pumpAndSettle();
    expect(find.text('Detail one'), findsNothing);
    final scope = tester.widget<PopScope<Object?>>(
      find.byWidgetPredicate((widget) => widget is PopScope),
    );
    expect(scope.canPop, isTrue);

    await pump(tester, 420);
    await tester.pumpAndSettle();
    expect(find.text('Detail one'), findsOneWidget);
  });

  testWidgets('a covering detail clears the status bar', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 40);
    await pump(tester, 420);
    await openOne(tester);

    expect(tester.getTopLeft(find.text('Detail one')).dy, greaterThan(40));
  });
}
