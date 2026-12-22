import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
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

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshQuietly);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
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

  Future<void> _openCreate() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const PlannerItemSheet(),
    );
  }

  Future<void> _openEdit(PlannerEntry entry) async {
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => PlannerItemSheet(draft: draft),
    );
  }

  /// Whether [entry] belongs to a repeating event series.
  ///
  /// The agenda does not carry recurrence, so the event is read again. A read
  /// failure only means the dialog uses the generic wording.
  Future<bool> _isSeries(PlannerEntry entry) async {
    if (entry.kind != UpcomingKind.event) return false;
    try {
      final draft = await ref.read(plannerControllerProvider).loadDraft(entry);
      return draft?.recurrenceRule != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> _delete(PlannerEntry entry) async {
    final isSeries = await _isSeries(entry);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isSeries ? 'Delete series?' : 'Delete item?'),
        content: Text(
          isSeries
              ? '"${entry.title}" and every occurrence in its series will be '
                    'removed from your planner.'
              : '"${entry.title}" will be removed from your planner.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('planner-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('planner-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isSeries ? 'Delete series' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(plannerControllerProvider).delete(entry);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The item could not be deleted. Nothing was removed.'),
        ),
      );
    }
  }

  Future<void> _complete(PlannerEntry entry) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(plannerControllerProvider).completeTodo(entry.sourceId);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('"${entry.title}" marked done.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await ref
                    .read(plannerControllerProvider)
                    .reopenTodo(entry.sourceId);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      '"${entry.title}" reopened; its reminders stay '
                      'disabled.',
                    ),
                  ),
                );
              } catch (_) {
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

    return Column(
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
        SingleChildScrollView(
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
                    onSelected: (_) =>
                        ref.read(plannerFilterProvider.notifier).select(option),
                  ),
                ),
            ],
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
            ),
          ),
        ),
      ],
    );
  }
}
