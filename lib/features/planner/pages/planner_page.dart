import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/two_pane_layout.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import '../utils/planner_display.dart';
import '../widgets/planner_agenda_view.dart';
import '../widgets/planner_item_sheet.dart';

/// Planner: the upcoming agenda of events, reminders and to-dos.
///
/// The list is grouped by day and filtered by kind. Every write goes through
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
    ref.invalidate(plannerAgendaProvider);
  }

  Future<void> _refresh() async {
    ref.invalidate(plannerAgendaProvider);
    try {
      await ref.read(plannerAgendaProvider.future);
    } catch (_) {
      // The agenda view shows its own safe error state.
    }
  }

  Future<void> _openCreate() => _openForm();

  /// Shows the form in the pane, or in a sheet when there is no room for one.
  Future<void> _openForm({PlannerDraft? draft, String? entryKey}) async {
    if (!TwoPaneLayout.isWide(context)) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => PlannerItemSheet(draft: draft),
      );
    }
    if (!await _pane.canLeave() || !mounted) return;
    _show(
      Scaffold(
        key: UniqueKey(),
        body: SafeArea(child: PlannerItemSheet(draft: draft)),
      ),
      entryKey: entryKey,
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
    await _openForm(draft: draft, entryKey: entry.key);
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

  Future<void> _delete(PlannerEntry entry) async {
    final isSeries = await _isSeries(entry);
    if (!mounted) return;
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
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(plannerControllerProvider).delete(entry);
      unawaited(AppHaptics.deleted());
      if (mounted) _closeIfOpen(entry);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The item could not be deleted. Nothing was removed.'),
        ),
      );
    }
  }

  /// Closes the form of an entry that has just left the agenda.
  void _closeIfOpen(PlannerEntry entry) {
    if (entry.key == _openKey) _show(null);
  }

  Future<void> _complete(PlannerEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    // Captured before any await: the undo action may run after this page is
    // disposed, when `ref` is no longer usable.
    final controller = ref.read(plannerControllerProvider);
    try {
      await controller.completeTodo(entry.sourceId);
      unawaited(AppHaptics.success());
      if (!mounted) return;
      _closeIfOpen(entry);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('"${entry.title}" marked done.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await controller.reopenTodo(entry.sourceId);
                unawaited(AppHaptics.success());
                if (!mounted) return;
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      '"${entry.title}" reopened; its reminders stay '
                      'disabled.',
                    ),
                  ),
                );
              } catch (_) {
                if (!mounted) return;
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('The item could not be reopened.'),
                  ),
                );
              }
            },
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The item could not be completed. Nothing changed.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filter = ref.watch(plannerFilterProvider);

    final agenda = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.lg,
            AppSpacing.xl,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Upcoming',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              FilledButton.tonalIcon(
                key: const ValueKey('planner-add'),
                onPressed: _openCreate,
                icon: const Icon(Symbols.add_rounded),
                label: const Text('Add'),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            child: Row(
              children: [
                for (final option in PlannerFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: ChoiceChip(
                      key: ValueKey('planner-filter-${option.name}'),
                      label: Text(option.label),
                      selected: filter == option,
                      onSelected: (_) => ref
                          .read(plannerFilterProvider.notifier)
                          .select(option),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: PlannerAgendaView(
              onCreate: _openCreate,
              onOpen: _openEdit,
              onDelete: _delete,
              onComplete: _complete,
              selectedKey: _openKey,
            ),
          ),
        ),
      ],
    );

    return TwoPaneLayout(
      controller: _pane,
      list: agenda,
      detail: _form,
      onCloseDetail: () => _show(null),
      placeholder: const EmptyState(
        icon: Symbols.event_note_rounded,
        title: 'Select an item',
        message: 'It opens here, beside your agenda.',
      ),
    );
  }
}
