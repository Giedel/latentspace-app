import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/shared/widgets/app_surface.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {bool disableAnimations = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

AnimatedScale _scale(WidgetTester tester) {
  return tester.widget<AnimatedScale>(
    find.descendant(
      of: find.byType(AppSurface),
      matching: find.byType(AnimatedScale),
    ),
  );
}

BoxDecoration _decoration(WidgetTester tester) {
  return tester
          .widget<AnimatedContainer>(
            find.descendant(
              of: find.byType(AppSurface),
              matching: find.byType(AnimatedContainer),
            ),
          )
          .decoration!
      as BoxDecoration;
}

void main() {
  testWidgets('interactive surfaces lift on hover and compress on press', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppSurface(
          onTap: () {},
          semanticLabel: 'Open workspace',
          child: const Text('Workspace'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_scale(tester).scale, 1);
    expect(_decoration(tester).boxShadow, isNull);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(AppSurface)));
    await tester.pumpAndSettle();
    expect(_decoration(tester).boxShadow, isNotNull);

    final press = await tester.startGesture(
      tester.getCenter(find.byType(AppSurface)),
    );
    await tester.pump();
    expect(_scale(tester).scale, lessThan(1));
    await press.up();
    await tester.pumpAndSettle();
    expect(_scale(tester).scale, 1);
  });

  testWidgets('keyboard focus draws a visible ring on surfaces', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      _host(
        AppSurface(
          onTap: () {},
          semanticLabel: 'Open workspace',
          child: const Text('Workspace'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final surfaceNode = tester.getSemantics(find.byType(AppSurface));
    expect(surfaceNode, isSemantics(isButton: true));
    expect(surfaceNode.label, contains('Open workspace'));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(_decoration(tester).border, isNotNull);

    semantics.dispose();
  });

  testWidgets('non-interactive surfaces stay quiet', (tester) async {
    await tester.pumpWidget(_host(const AppSurface(child: Text('Static'))));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(AppSurface),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(AppSurface),
        matching: find.byType(AnimatedScale),
      ),
      findsNothing,
    );
  });

  testWidgets('reduced motion removes surface animation durations', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AppSurface(onTap: () {}, child: const Text('Workspace')),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(_scale(tester).duration, Duration.zero);
  });
}
