import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/empty_state.dart';
import '../models/planner_item.dart';
import '../providers/planner_providers.dart';
import '../utils/planner_display.dart';

/// Events-only Agenda list inside a single surface card with colored left
/// accent bars, matching the redesign prototype.
class PlannerAgendaView extends ConsumerWidget {
  const PlannerAgendaView({
    super.key,
    required this.onCreate,
    required this.onOpen,
    required this.onDelete,
    this.selectedKey,
    this.footer,
  });

  final VoidCallback onCreate;
  final ValueChanged<PlannerEntry> onOpen;
  final ValueChanged<PlannerEntry> onDelete;

  /// Key of the entry that is open beside the agenda, if any.
  final String? selectedKey;

  /// Optional widget rendered below the agenda card (e.g. Reminders on phones).
  final Widget? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agenda = ref.watch(plannerAgendaProvider);

    return agenda.when(
      loading: () =>
          const SkeletonList(leading: true, label: 'Loading calendar'),
      error: (_, _) => _AgendaMessage(
        footer: footer,
        child: EmptyState(
          icon: Symbols.error_rounded,
          title: 'Your calendar could not be loaded',
          message:
              'Something went wrong while reading your events. Nothing was '
              'changed.',
          action: TextButton(
            onPressed: () => ref.invalidate(plannerAgendaProvider),
            child: const Text('Try again'),
          ),
        ),
      ),
      data: (data) => _EventAgendaList(
        data: data,
        onCreate: onCreate,
        onOpen: onOpen,
        selectedKey: selectedKey,
        footer: footer,
      ),
    );
  }
}

class _EventAgendaList extends ConsumerWidget {
  const _EventAgendaList({
    required this.data,
    required this.onCreate,
    required this.onOpen,
    this.selectedKey,
    this.footer,
  });

  final PlannerAgendaData data;
  final VoidCallback onCreate;
  final ValueChanged<PlannerEntry> onOpen;
  final String? selectedKey;
  final Widget? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(plannerClockProvider)();
    final events = [
      for (final item in data.upcoming)
        if (item.kind == UpcomingKind.event) PlannerEntry.fromUpcoming(item),
    ]..sort((a, b) => (a.at ?? now).compareTo(b.at ?? now));

    final bottomPadding = AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom;

    if (events.isEmpty) {
      return _AgendaMessage(
        footer: footer,
        child: AppSurface(
          tone: AppSurfaceTone.plain,
          border: true,
          radius: AppRadius.lg,
          padding: const EdgeInsetsDirectional.all(AppSpacing.xl),
          child: EmptyState(
            icon: Symbols.calendar_month_rounded,
            title: 'No upcoming events',
            message: 'Events you add appear here in chronological order.',
            action: FilledButton(
              onPressed: onCreate,
              child: const Text('Add event'),
            ),
          ),
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    return ListView(
      key: const ValueKey('planner-agenda-list'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        bottomPadding,
      ),
      children: [
        AppSurface(
          tone: AppSurfaceTone.plain,
          border: true,
          radius: AppRadius.lg,
          padding: const EdgeInsetsDirectional.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < events.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: AppSizes.hairline,
                    thickness: AppSizes.hairline,
                    color: colors.outlineVariant.withValues(alpha: 0.45),
                  ),
                _AgendaEventRow(
                  key: ValueKey('planner-item-${events[i].key}'),
                  entry: events[i],
                  now: now,
                  selected: events[i].key == selectedKey,
                  onTap: () => onOpen(events[i]),
                ),
              ],
            ],
          ),
        ),
        if (footer != null) ...[
          const SizedBox(height: AppSpacing.xl),
          footer!,
        ],
      ],
    );
  }
}

class _AgendaEventRow extends StatelessWidget {
  const _AgendaEventRow({
    super.key,
    required this.entry,
    required this.now,
    required this.selected,
    required this.onTap,
  });

  final PlannerEntry entry;
  final DateTime now;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = eventColorOf(context, entry.color);
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    final meta = _metaLabel(use24HourFormat: use24HourFormat);
    final multiDays = _multiDayCount();

    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.35)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: Container(width: 4, color: accent),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          entry.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            meta,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (multiDays != null || entry.isRecurring)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppSpacing.sm,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppSpacing.xs,
                      children: [
                        if (multiDays != null) _MetaBadge(label: '${multiDays}d'),
                        if (entry.isRecurring)
                          const _MetaBadge(label: 'Repeats'),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int? _multiDayCount() {
    if (!entry.allDay || entry.firstDay == null || entry.lastDay == null) {
      return null;
    }
    final days = entry.lastDay!.difference(entry.firstDay!).inDays + 1;
    return days > 1 ? days : null;
  }

  String _metaLabel({required bool use24HourFormat}) {
    final parts = <String>[];
    if (entry.allDay && entry.firstDay != null && entry.lastDay != null) {
      parts.add(
        plannerWholeDaysLabel(entry.firstDay!, entry.lastDay!, showDay: true),
      );
    } else if (entry.at != null) {
      final local = entry.at!.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      final dayText = plannerDayLabel(day, now: now);
      final timeText = plannerTimeRangeLabel(
        entry.at!,
        entry.endAt,
        use24HourFormat: use24HourFormat,
      );
      parts.add('$dayText · $timeText');
    }
    final location = entry.location?.trim();
    if (location != null && location.isNotEmpty) {
      parts.add(location);
    }
    return parts.join(' · ');
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Centers a message and keeps it scrollable on small or large-text screens.
class _AgendaMessage extends StatelessWidget {
  const _AgendaMessage({required this.child, this.footer});

  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.xl,
        AppSpacing.md,
        AppSpacing.xl,
        AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        child,
        if (footer != null) ...[
          const SizedBox(height: AppSpacing.xl),
          footer!,
        ],
      ],
    );
  }
}
