import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/finance/money.dart';
import '../../../core/scheduling/event_details.dart';
import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/services/service_providers.dart';
import '../utils/calendar_layout.dart';
import 'planner_providers.dart';

/// The ways the Calendar page shows time.
enum CalendarView {
  timeline('Timeline'),
  month('Month'),
  agenda('Agenda');

  const CalendarView(this.label);

  final String label;
}

/// Days from [from] up to, but not including, [to], as local midnights.
typedef CalendarRange = ({DateTime from, DateTime to});

/// What the Calendar page shows.
@immutable
class CalendarSelection {
  const CalendarSelection({
    required this.view,
    required this.day,
    this.showsTodos = true,
  });

  final CalendarView view;

  /// The selected day, as a local midnight.
  final DateTime day;

  /// Whether due to-dos are shown next to events.
  final bool showsTodos;

  /// The days to load: all weeks around [day] that can be on screen, whatever
  /// weekday they start on.
  CalendarRange get range {
    if (view == CalendarView.month) {
      return (
        from: DateTime(day.year, day.month, -5),
        to: DateTime(day.year, day.month + 1, 7),
      );
    }
    final monday = startOfWeek(day, DateTime.monday);
    return (from: addCalendarDays(monday, -6), to: addCalendarDays(monday, 13));
  }

  CalendarSelection copyWith({
    CalendarView? view,
    DateTime? day,
    bool? showsTodos,
  }) => CalendarSelection(
    view: view ?? this.view,
    day: day ?? this.day,
    showsTodos: showsTodos ?? this.showsTodos,
  );
}

class CalendarSelectionController extends Notifier<CalendarSelection> {
  @override
  CalendarSelection build() => CalendarSelection(
    view: CalendarView.timeline,
    day: calendarDay(ref.watch(plannerClockProvider)()),
  );

  void show(CalendarView view) => state = state.copyWith(view: view);

  void selectDay(DateTime day) => state = state.copyWith(day: calendarDay(day));

  /// Opens [day] with its hours.
  void openDay(DateTime day) => state = state.copyWith(
    view: CalendarView.timeline,
    day: calendarDay(day),
  );

  /// Moves by whole weeks or months, whatever the view shows.
  void step(int count) {
    final day = state.day;
    if (state.view != CalendarView.month) {
      return selectDay(addCalendarDays(day, 7 * count));
    }
    // The 31st becomes the last day of a shorter month.
    final last = DateTime(day.year, day.month + count + 1, 0);
    selectDay(
      DateTime(last.year, last.month, day.day > last.day ? last.day : day.day),
    );
  }

  void toggleTodos() => state = state.copyWith(showsTodos: !state.showsTodos);
}

final calendarSelectionProvider =
    NotifierProvider<CalendarSelectionController, CalendarSelection>(
      CalendarSelectionController.new,
    );

/// The items of the days around the selected one.
class CalendarData {
  const CalendarData(this.items, {required this.range});

  /// The days that were read.
  final CalendarRange range;

  /// Events, open to-dos, reminders and bills, soonest first.
  final List<UpcomingItem> items;

  bool isShown(UpcomingItem item, {required bool withTodos}) =>
      withTodos || item.kind != UpcomingKind.todo;

  List<UpcomingItem> on(DateTime day, {required bool withTodos}) => [
    for (final item in items)
      if (isShown(item, withTodos: withTodos) && item.covers(day)) item,
  ];
}

/// Bills are shown like all-day events, but belong to Finances.
extension CalendarBill on UpcomingItem {
  static const _prefix = 'bill:';

  bool get isBill => key.startsWith(_prefix);

  static UpcomingItem from(FinanceBill bill, DateTime dueOn) => UpcomingItem(
    key: '$_prefix${bill.id}:${dueOn.toIso8601String()}',
    kind: UpcomingKind.event,
    sourceId: bill.id,
    title: bill.name,
    subtitle: Money(
      minorUnits: bill.amountMinor,
      currency: bill.currency,
    ).format(),
    at: DateTime(dueOn.year, dueOn.month, dueOn.day).toUtc(),
    endAt: DateTime(dueOn.year, dueOn.month, dueOn.day + 1).toUtc(),
    firstDay: dueOn,
    lastDay: dueOn,
    color: EventColor.amber,
  );
}

final calendarRangeDataProvider = FutureProvider.autoDispose
    .family<CalendarData, CalendarRange>((ref, range) async {
      ref.reloadWhenChanged(
        (database) => [
          database.scheduleEvents,
          database.todoItems,
          database.reminders,
          database.financeBills,
        ],
      );
      final (:from, :to) = range;
      final finance = ref.watch(financeServiceProvider);
      final items = await ref
          .watch(schedulingServiceProvider)
          .getCalendar(from, to);
      final bills = [
        for (final bill in await finance.listActiveBills())
          if (bill.showOnCalendar)
            for (final dueOn in finance.billDueDates(bill, from, to))
              CalendarBill.from(bill, dueOn),
      ];
      return CalendarData(
        [...items, ...bills]..sort((a, b) => a.at.compareTo(b.at)),
        range: range,
      );
    });

final calendarDataProvider = FutureProvider.autoDispose<CalendarData>((
  ref,
) async {
  final range = ref.watch(
    calendarSelectionProvider.select((selection) => selection.range),
  );
  return ref.watch(calendarRangeDataProvider(range).future);
});
