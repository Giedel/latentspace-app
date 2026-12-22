import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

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
class PlannerPage extends ConsumerWidget {
  const PlannerPage({super.key});

  Future<void> _openCreate(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const PlannerItemSheet(),
    );
  }

  Future<void> _openEdit(
    BuildContext context,
    WidgetRef ref,
    PlannerEntry entry,
  ) async {
    final draft = await ref.read(plannerControllerProvider).loadDraft(entry);
    if (!context.mounted) return;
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

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    PlannerEntry entry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text('"${entry.title}" will be removed from your planner.'),
        actions: [
          TextButton(
            key: const ValueKey('planner-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('planner-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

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

  Future<void> _complete(
    BuildContext context,
    WidgetRef ref,
    PlannerEntry entry,
  ) async {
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
  Widget build(BuildContext context, WidgetRef ref) {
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
                onPressed: () => _openCreate(context),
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
          child: PlannerAgendaView(
            onCreate: () => _openCreate(context),
            onOpen: (entry) => _openEdit(context, ref, entry),
            onDelete: (entry) => _delete(context, ref, entry),
            onComplete: (entry) => _complete(context, ref, entry),
          ),
        ),
      ],
    );
  }
}
