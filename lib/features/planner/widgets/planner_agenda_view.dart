import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import '../utils/planner_display.dart';
import 'planner_item_tile.dart';

/// The Planner list: overdue to-dos, the upcoming agenda grouped by day, and
/// undated to-dos under "Anytime", with loading, empty and safe error states.
class PlannerAgendaView extends ConsumerWidget {
  const PlannerAgendaView({
    super.key,
    required this.onCreate,
    required this.onOpen,
    required this.onDelete,
    required this.onComplete,
  });

  final VoidCallback onCreate;
  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<PlannerEntry> onDelete;
  final ValueChanged<PlannerEntry> onComplete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agenda = ref.watch(plannerAgendaProvider);

    return agenda.when(
      loading: () => const _AgendaSkeleton(),
      error: (_, _) => _AgendaMessage(
        child: EmptyState(
          icon: Symbols.error_rounded,
          title: 'Your planner could not be loaded',
          message:
              'Something went wrong while reading your items. Nothing was '
              'changed.',
          action: TextButton(
            onPressed: () => ref.invalidate(plannerAgendaProvider),
            child: const Text('Try again'),
          ),
        ),
      ),
      data: (data) => _PlannerList(
        data: data,
        onCreate: onCreate,
        onOpen: onOpen,
        onDelete: onDelete,
        onComplete: onComplete,
      ),
    );
  }
}

class _PlannerList extends ConsumerWidget {
  const _PlannerList({
    required this.data,
    required this.onCreate,
    required this.onOpen,
    required this.onDelete,
    required this.onComplete,
  });

  final PlannerAgendaData data;
  final VoidCallback onCreate;
  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<PlannerEntry> onDelete;
  final ValueChanged<PlannerEntry> onComplete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(plannerFilterProvider);
    final now = ref.watch(plannerClockProvider)();

    final upcoming = data.upcoming
        .where((item) => filter.matches(item.kind))
        .map(PlannerEntry.fromUpcoming);
    final showTodos =
        filter == PlannerFilter.all || filter == PlannerFilter.todos;
    final overdueList = showTodos
        ? data.overdueTodos.map(PlannerEntry.fromTodo).toList()
        : const <PlannerEntry>[];
    final laterList = showTodos
        ? data.laterTodos.map(PlannerEntry.fromTodo).toList()
        : const <PlannerEntry>[];
    final undatedList = showTodos
        ? data.undatedTodos.map(PlannerEntry.fromTodo).toList()
        : const <PlannerEntry>[];

    final groups = <DateTime, List<PlannerEntry>>{};
    for (final entry in upcoming) {
      final local = entry.at!.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      (groups[day] ??= []).add(entry);
    }

    if (groups.isEmpty &&
        overdueList.isEmpty &&
        laterList.isEmpty &&
        undatedList.isEmpty) {
      return _AgendaMessage(
        child: EmptyState(
          icon: _filterIcon(filter),
          title: _emptyTitle(filter),
          message: filter == PlannerFilter.all
              ? 'Events, reminders and to-dos you add appear here, grouped '
                    'by day.'
              : 'Nothing matches this filter right now.',
          action: filter == PlannerFilter.all
              ? FilledButton(
                  onPressed: onCreate,
                  child: const Text('Add your first item'),
                )
              : TextButton(
                  onPressed: () => ref
                      .read(plannerFilterProvider.notifier)
                      .select(PlannerFilter.all),
                  child: const Text('Show all'),
                ),
        ),
      );
    }

    Widget tile(PlannerEntry entry, {bool showDay = false}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: PlannerItemTile(
          key: ValueKey('planner-item-${entry.key}'),
          entry: entry,
          showDay: showDay,
          onTap: () => onOpen(entry),
          onDelete: () => onDelete(entry),
          onComplete: entry.kind == UpcomingKind.todo
              ? () => onComplete(entry)
              : null,
        ),
      );
    }

    final rows = <Widget>[
      if (overdueList.isNotEmpty) ...[
        const _DayHeader(label: 'Overdue'),
        for (final entry in overdueList) tile(entry, showDay: true),
      ],
      for (final group in groups.entries) ...[
        _DayHeader(label: plannerDayLabel(group.key, now: now)),
        for (final entry in group.value) tile(entry),
      ],
      if (laterList.isNotEmpty) ...[
        const _DayHeader(label: 'Later'),
        for (final entry in laterList) tile(entry, showDay: true),
      ],
      if (undatedList.isNotEmpty) ...[
        const _DayHeader(label: 'Anytime'),
        for (final entry in undatedList) tile(entry),
      ],
    ];

    return ListView.builder(
      key: const ValueKey('planner-agenda-list'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.xxxl,
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index],
    );
  }

  static IconData _filterIcon(PlannerFilter filter) {
    return switch (filter) {
      PlannerFilter.all => Symbols.calendar_month_rounded,
      PlannerFilter.events => Symbols.event_rounded,
      PlannerFilter.reminders => Symbols.notifications_active_rounded,
      PlannerFilter.todos => Symbols.checklist_rounded,
    };
  }

  static String _emptyTitle(PlannerFilter filter) {
    return switch (filter) {
      PlannerFilter.all => 'Nothing planned yet',
      PlannerFilter.events => 'No events coming up',
      PlannerFilter.reminders => 'No reminders coming up',
      PlannerFilter.todos => 'No to-dos coming up',
    };
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Text(
        label,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Centers a message and keeps it scrollable on small or large-text screens.
class _AgendaMessage extends StatelessWidget {
  const _AgendaMessage({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: child,
      ),
    );
  }
}

/// A quiet placeholder while the agenda loads.
///
/// It is static on purpose: a repeating shimmer would never settle in tests
/// and would keep the screen busy for no reason.
class _AgendaSkeleton extends StatelessWidget {
  const _AgendaSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    Widget bar(double widthFactor, double height) {
      return FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(AppRadius.xs),
          ),
        ),
      );
    }

    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.xxxl,
        ),
        children: [
          for (var index = 0; index < 4; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppSurface(
                tone: AppSurfaceTone.plain,
                border: true,
                radius: AppRadius.lg,
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest.withValues(
                          alpha: 0.6,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bar(0.55, 12),
                          const SizedBox(height: AppSpacing.sm),
                          bar(0.3, 10),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
