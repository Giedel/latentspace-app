import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/section_fab.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../../shell/controllers/shell_navigation_controller.dart';
import '../../shell/models/shell_destination.dart';
import '../../settings/controllers/manual_input_controller.dart';
import '../models/planner_item.dart';
import '../providers/calendar_providers.dart';
import '../providers/planner_providers.dart';
import '../utils/calendar_layout.dart';
import '../utils/complete_todo.dart';
import '../widgets/calendar_reminder_panel.dart';
import '../widgets/calendar_toolbar.dart';
import '../widgets/calendar_view_body.dart';
import '../widgets/calendar_week_strip.dart';
import '../widgets/planner_agenda_view.dart';
import '../widgets/planner_item_sheet.dart';

/// Calendar: a day with its hours, a month, or the agenda of what comes next.
///
/// The agenda is grouped by day and filtered by kind. Every write goes through
/// the scheduling domain service; failures stay one safe sentence.
class PlannerPage extends ConsumerStatefulWidget {
  const PlannerPage({super.key});

  @override
  ConsumerState<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends ConsumerState<PlannerPage> {
  late final AppLifecycleListener _lifecycle;
  final DetailPaneController _pane = DetailPaneController();

  /// The form beside the agenda on wide windows, and the entry it edits.
  Widget? _form;
  String? _openKey;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshQuietly);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _pane.dispose();
    super.dispose();
  }

  void _refreshQuietly() {
    if (!mounted) return;
    ref
      ..invalidate(plannerAgendaProvider)
      ..invalidate(calendarDataProvider);
  }

  Future<void> _refresh() async {
    ref.invalidate(plannerAgendaProvider);
    try {
      await ref.read(plannerAgendaProvider.future);
    } catch (_) {
      // The agenda view shows its own safe error state.
    }
  }

  /// Starts creating an event on the selected day.
  Future<void> _openCreate() {
    final selection = ref.read(calendarSelectionProvider);
    final day = selection.day;
    final now = ref.read(plannerClockProvider)();
    return _openCreateAt(
      DateTime(
        day.year,
        day.month,
        day.day,
        day == calendarDay(now) ? now.hour + 1 : _defaultHour,
      ),
    );
  }

  static const _defaultHour = 9;

  Future<void> _openCreateAt(DateTime start, {DateTime? end}) => _openForm(
    draft: PlannerDraft(
      kind: UpcomingKind.event,
      title: '',
      at: start,
      endAt: end ?? start.add(const Duration(hours: 1)),
    ),
  );

  Future<void> _openCreateReminder() {
    final selection = ref.read(calendarSelectionProvider);
    final day = selection.day;
    final now = ref.read(plannerClockProvider)();
    final at = DateTime(
      day.year,
      day.month,
      day.day,
      day == calendarDay(now) ? now.hour + 1 : _defaultHour,
    );
    return _openForm(
      draft: PlannerDraft(
        kind: UpcomingKind.reminder,
        title: '',
        at: at,
      ),
    );
  }

  Future<void> _reschedule(
    UpcomingItem item,
    DateTime start,
    DateTime end,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(plannerControllerProvider);
    try {
      final entry = PlannerEntry.fromUpcoming(item);
      final draft = await controller.loadDraft(entry);
      if (draft == null) return;
      await controller.save(
        PlannerDraft(
          kind: draft.kind,
          id: draft.id,
          title: draft.title,
          at: start,
          endAt: end,
          allDay: draft.allDay,
          location: draft.location,
          color: draft.color,
          reminderLead: draft.reminderLead,
          recurrenceRule: draft.recurrenceRule,
          parentTitle: draft.parentTitle,
          listId: draft.listId,
        ),
      );
      unawaited(AppHaptics.success());
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The event could not be moved. Nothing was changed.'),
        ),
      );
    }
  }

  /// Shows the form in the pane, or in a sheet when there is no room for one.
  Future<void> _openForm({PlannerDraft? draft, PlannerEntry? entry}) async {
    Widget form() => PlannerItemSheet(
      draft: draft,
      onDelete: entry == null ? null : () => _delete(entry),
    );
    if (!TwoPaneLayout.isWide(context)) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => form(),
      );
    }
    if (!await _pane.canLeave() || !mounted) return;
    _show(
      Scaffold(
        key: UniqueKey(),
        body: SafeArea(child: form()),
      ),
      entryKey: entry?.key,
    );
  }

  void _show(Widget? form, {String? entryKey}) {
    _pane.reset();
    setState(() {
      _form = form;
      _openKey = entryKey;
    });
  }

  Future<void> _openEdit(PlannerEntry entry) async {
    if (entry.key == _openKey) return;
    final PlannerDraft? draft;
    try {
      draft = await ref.read(plannerControllerProvider).loadDraft(entry);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This item could not be opened. Nothing was changed.'),
        ),
      );
      return;
    }
    if (!mounted) return;
    if (draft == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This item is no longer available.')),
      );
      ref.invalidate(plannerAgendaProvider);
      return;
    }
    await _openForm(draft: draft, entry: entry);
  }

  /// Whether [entry] belongs to a repeating event series.
  ///
  /// The agenda does not carry recurrence, so the event is read again. Null
  /// means the recurrence could not be read; deleting an event removes the
  /// whole series, so the dialog must not claim a plain item then.
  Future<bool?> _isSeries(PlannerEntry entry) async {
    if (entry.kind != UpcomingKind.event) return false;
    try {
      final draft = await ref.read(plannerControllerProvider).loadDraft(entry);
      return draft?.recurrenceRule != null;
    } catch (_) {
      return null;
    }
  }

  /// Asks, then deletes. Returns whether [entry] is gone.
  Future<bool> _delete(PlannerEntry entry) async {
    final isSeries = await _isSeries(entry);
    if (!mounted) return false;
    final (title, message, confirmLabel) = switch (isSeries) {
      true => (
        'Delete series?',
        '"${entry.title}" and every occurrence in its series will be '
            'removed from your calendar.',
        'Delete series',
      ),
      null => (
        'Delete event?',
        '"${entry.title}" will be removed from your calendar, including every '
            'occurrence if it repeats.',
        'Delete event',
      ),
      false => (
        'Delete item?',
        '"${entry.title}" will be removed from your calendar.',
        'Delete',
      ),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            key: const ValueKey('planner-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('planner-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(plannerControllerProvider).delete(entry);
      unawaited(AppHaptics.deleted());
      if (mounted) _closeIfOpen(entry);
      return true;
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The item could not be deleted. Nothing was removed.'),
        ),
      );
      return false;
    }
  }

  /// Closes the form of an entry that has just left the agenda.
  void _closeIfOpen(PlannerEntry entry) {
    if (entry.key == _openKey) _show(null);
  }

  Future<void> _complete(PlannerEntry entry) async {
    final isDone = await completeTodoWithUndo(
      controller: ref.read(plannerControllerProvider),
      messenger: ScaffoldMessenger.of(context),
      id: entry.sourceId,
      title: entry.title,
    );
    if (isDone && mounted) _closeIfOpen(entry);
  }

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(calendarSelectionProvider);
    final controller = ref.read(calendarSelectionProvider.notifier);
    final today = calendarDay(ref.watch(plannerClockProvider)());
    final isAgenda = selection.view == CalendarView.agenda;
    final isWide = TwoPaneLayout.isWide(context);
    final reminders = CalendarReminderPanel(
      onOpen: _openEdit,
      onDelete: _delete,
    );
    final agendaCalendar = ref.watch(calendarDataProvider).value;

    final agenda = Column(
      children: [
        CalendarWeekStrip(
          selection: selection,
          today: today,
          data: agendaCalendar?.range == selection.range
              ? agendaCalendar
              : null,
          onSelect: controller.selectDay,
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: PlannerAgendaView(
              onCreate: _openCreate,
              onOpen: _openEdit,
              onDelete: _delete,
              selectedKey: _openKey,
              footer: isWide ? null : reminders,
            ),
          ),
        ),
      ],
    );

    return Stack(
      children: [
        TwoPaneLayout(
          controller: _pane,
          isListWide: true,
          list: Column(
            children: [
              const CalendarToolbar(),
              Expanded(
                child: isAgenda
                    ? agenda
                    : CalendarViewBody(
                        onOpen: _openEdit,
                        onOpenBill: (_) => ref
                            .read(shellNavigationControllerProvider.notifier)
                            .selectTab(ShellDestination.finances),
                        onComplete: _complete,
                        onCreateAt: _openCreateAt,
                        onCreateRange: (start, end) =>
                            _openCreateAt(start, end: end),
                        onReschedule: _reschedule,
                      ),
              ),
            ],
          ),
          detail: _form,
          onCloseDetail: () => _show(null),
          placeholder: SingleChildScrollView(child: reminders),
        ),
        if (ref.watch(manualInputButtonsControllerProvider).value ?? false)
          SectionFab(
            fabKey: const ValueKey('planner-add'),
            tooltip: 'Add to calendar',
            actions: [
              SectionFabAction(
                key: const ValueKey('planner-add-event'),
                icon: Symbols.event_rounded,
                label: 'Event',
                onPressed: _openCreate,
              ),
              SectionFabAction(
                key: const ValueKey('planner-add-reminder'),
                icon: Symbols.notifications_rounded,
                label: 'Reminder',
                onPressed: _openCreateReminder,
              ),
            ],
          ),
      ],
    );
  }
}
