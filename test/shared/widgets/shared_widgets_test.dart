import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/theme/app_theme.dart';
import 'package:latentspace/shared/widgets/app_icon_badge.dart';
import 'package:latentspace/shared/widgets/app_reveal.dart';
import 'package:latentspace/shared/widgets/empty_state.dart';
import 'package:latentspace/shared/widgets/section_header.dart';
import 'package:latentspace/shared/widgets/status_chip.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {bool disableAnimations = false}) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

void main() {
  group('EmptyState', () {
    testWidgets('shows its icon, title, message and action', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          EmptyState(
            icon: Symbols.note_stack_rounded,
            title: 'No notes yet',
            message: 'They appear here.',
            action: TextButton(
              onPressed: () => taps++,
              child: const Text('New note'),
            ),
          ),
        ),
      );

      expect(find.byIcon(Symbols.note_stack_rounded), findsOneWidget);
      expect(find.text('No notes yet'), findsOneWidget);
      expect(find.text('They appear here.'), findsOneWidget);
      await tester.tap(find.text('New note'));
      expect(taps, 1);
    });

    testWidgets('leaves out a message and action it was not given', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const EmptyState(icon: Symbols.lock_rounded, title: 'Nothing')),
      );

      expect(find.byType(Text), findsOneWidget);
    });
  });

  group('AppReveal', () {
    double opacity(WidgetTester tester) => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byType(AppReveal),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;

    testWidgets('fades its child in once', (tester) async {
      await tester.pumpWidget(_app(const AppReveal(child: Text('Hello'))));
      expect(opacity(tester), 0);

      await tester.pumpAndSettle();
      expect(opacity(tester), 1);
    });

    testWidgets('shows its child at once when animations are disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const AppReveal(child: Text('Hello')), disableAnimations: true),
      );

      expect(find.text('Hello'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppReveal),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('SectionHeader', () {
    testWidgets('runs its action', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          SectionHeader(
            title: 'Recent',
            actionLabel: 'View all',
            onAction: () => taps++,
          ),
        ),
      );

      await tester.tap(find.text('View all'));
      expect(taps, 1);
    });

    testWidgets('hides an action that has no callback', (tester) async {
      await tester.pumpWidget(
        _app(const SectionHeader(title: 'Recent', actionLabel: 'View all')),
      );

      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('View all'), findsNothing);
    });
  });

  testWidgets('StatusChip shows its label in the status color', (tester) async {
    const color = Color(0xFF336699);
    await tester.pumpWidget(
      _app(const StatusChip(label: 'Completed', color: color)),
    );

    expect(tester.widget<Text>(find.text('Completed')).style?.color, color);
  });

  group('AppIconBadge', () {
    testWidgets('uses the theme accent by default', (tester) async {
      await tester.pumpWidget(
        _app(const AppIconBadge(icon: Symbols.lock_rounded)),
      );

      expect(
        tester.widget<Icon>(find.byIcon(Symbols.lock_rounded)).color,
        AppTheme.lightTheme.colorScheme.primary,
      );
      expect(tester.getSize(find.byType(AppIconBadge)), const Size(44, 44));
    });

    testWidgets('accepts its own size and color', (tester) async {
      const color = Color(0xFF336699);
      await tester.pumpWidget(
        _app(
          const AppIconBadge(
            icon: Symbols.lock_rounded,
            size: 32,
            color: color,
          ),
        ),
      );

      expect(
        tester.widget<Icon>(find.byIcon(Symbols.lock_rounded)).color,
        color,
      );
      expect(tester.getSize(find.byType(AppIconBadge)), const Size(32, 32));
    });
  });
}
