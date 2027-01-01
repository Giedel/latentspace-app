import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/features/planner/providers/calendar_providers.dart';
import 'package:latentspace/features/planner/widgets/calendar_week_strip.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (weekday, day) in [('Sunday', 20), ('Saturday', 26)]) {
    testWidgets('opens on the week of a $weekday', (tester) async {
      final date = DateTime(2026, 12, day);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CalendarWeekStrip(
              selection: CalendarSelection(
                view: CalendarView.agenda,
                day: date,
              ),
              today: date,
              data: null,
              onSelect: (_) {},
            ),
          ),
        ),
      );
      // The week starts on Sunday in the default locale.
      expect(find.byKey(const ValueKey('calendar-day-12-20')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-day-12-26')), findsOneWidget);
    });
  }
}
