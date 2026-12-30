import 'package:latentspace/features/planner/providers/calendar_providers.dart';

/// Opens the Calendar page with its agenda, for tests about that view.
final opensAgendaView = calendarSelectionProvider.overrideWith(
  _AgendaSelection.new,
);

class _AgendaSelection extends CalendarSelectionController {
  @override
  CalendarSelection build() =>
      super.build().copyWith(view: CalendarView.agenda);
}
