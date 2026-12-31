import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../../../shared/widgets/app_icon_badge.dart';
import '../../../shared/widgets/app_surface.dart';
import '../models/planner_item.dart';
import '../utils/planner_display.dart';

enum _RowAction { edit, delete }

/// One row of the Planner list: a leading type mark, the title with its
/// context, and the row actions.
///
/// A to-do gets a completion checkbox; every kind can be opened for editing or
/// deleted through the overflow menu.
class PlannerItemTile extends StatelessWidget {
  const PlannerItemTile({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onDelete,
    this.onComplete,
    this.showDay = false,
    this.selected = false,
  });

  final PlannerEntry entry;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// Marks a to-do done; null for kinds that are not completable.
  final VoidCallback? onComplete;

  /// Shows the date next to the time, for rows without a day header.
  final bool showDay;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = entry.subtitle ?? entry.location;
    final showSubtitle =
        subtitle != null &&
        subtitle.trim().isNotEmpty &&
        subtitle.trim() != entry.title.trim();
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    final time = entry.at == null
        ? null
        : _timeLabel(entry, use24HourFormat: use24HourFormat);

    return AppSurface(
      tone: AppSurfaceTone.plain,
      elevated: true,
      radius: AppRadius.lg,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      selected: selected,
      onTap: onTap,
      semanticLabel: _semanticLabel(
        showSubtitle: showSubtitle,
        use24HourFormat: use24HourFormat,
      ),
      child: Row(
        children: [
          // The checkbox keeps its full touch target but lines up with the
          // 40 px marks of the other rows.
          SizedBox(
            width: AppSizes.minTapTarget,
            child: Center(
              child: _Leading(entry: entry, onComplete: onComplete),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                if (showSubtitle) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (time != null) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Row(
                    children: [
                      Icon(
                        Symbols.schedule_rounded,
                        size: AppSizes.iconSm,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          time,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          PopupMenuButton<_RowAction>(
            key: ValueKey('planner-menu-${entry.key}'),
            tooltip: 'Actions for ${entry.title}',
            icon: Icon(
              Symbols.more_vert_rounded,
              color: colors.onSurfaceVariant,
            ),
            onSelected: (action) {
              switch (action) {
                case _RowAction.edit:
                  onTap();
                case _RowAction.delete:
                  onDelete();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: _RowAction.edit, child: Text('Edit')),
              PopupMenuItem(value: _RowAction.delete, child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }

  String _timeLabel(PlannerEntry entry, {required bool use24HourFormat}) {
    if (entry.allDay) {
      return plannerWholeDaysLabel(
        entry.firstDay!,
        entry.lastDay!,
        showDay: showDay,
      );
    }
    if (showDay) {
      return plannerDateTimeRangeLabel(
        entry.at!,
        entry.endAt,
        use24HourFormat: use24HourFormat,
      );
    }
    return plannerTimeRangeLabel(
      entry.at!,
      entry.endAt,
      use24HourFormat: use24HourFormat,
    );
  }

  String _semanticLabel({
    required bool showSubtitle,
    required bool use24HourFormat,
  }) {
    final parts = [plannerKindLabel(entry.kind), entry.title];
    if (entry.subtitle != null && showSubtitle) {
      parts.add('for ${entry.subtitle}');
    }
    if (entry.location case final location?) parts.add('at $location');
    if (entry.at != null) {
      parts.add(_timeLabel(entry, use24HourFormat: use24HourFormat));
    }
    return parts.join(', ');
  }
}

/// The type mark, or the completion checkbox for a to-do.
class _Leading extends StatelessWidget {
  const _Leading({required this.entry, required this.onComplete});

  final PlannerEntry entry;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (entry.kind == UpcomingKind.todo) {
      return Semantics(
        label: 'Mark "${entry.title}" done',
        child: Checkbox(
          key: ValueKey('planner-complete-${entry.key}'),
          value: false,
          onChanged: onComplete == null ? null : (_) => onComplete!(),
          materialTapTargetSize: MaterialTapTargetSize.padded,
        ),
      );
    }

    final (icon, color) = switch (entry.kind) {
      UpcomingKind.event => (
        Symbols.event_rounded,
        eventColorOf(context, entry.color),
      ),
      UpcomingKind.reminder => (
        Symbols.notifications_active_rounded,
        colors.tertiary,
      ),
      UpcomingKind.todo => (Symbols.checklist_rounded, colors.secondary),
    };
    return AppIconBadge(icon: icon, size: 40, color: color);
  }
}
