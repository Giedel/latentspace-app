import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/upcoming_agenda.dart';
import '../../../core/theme/app_tokens.dart';
import '../utils/planner_display.dart';

/// The simple repeat choices of a new event, as (rule, label) pairs.
///
/// A null rule means the event does not repeat.
const List<(String?, String)> plannerRepeatOptions = [
  (null, 'Does not repeat'),
  ('FREQ=DAILY', 'Every day'),
  ('FREQ=WEEKLY', 'Every week'),
  ('FREQ=MONTHLY', 'Every month'),
];

/// A human sentence for a stored recurrence rule.
String plannerRepeatLabel(String rule) {
  for (final option in plannerRepeatOptions) {
    if (option.$1 == rule) return 'Repeats: ${option.$2.toLowerCase()}';
  }
  return 'Repeats on a custom schedule';
}

/// The kind switch of the create sheet.
class PlannerTypeSelector extends StatelessWidget {
  const PlannerTypeSelector({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final UpcomingKind selected;
  final ValueChanged<UpcomingKind> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final kind in UpcomingKind.values)
          ChoiceChip(
            key: ValueKey('planner-type-${kind.name}'),
            label: Text(plannerKindLabel(kind)),
            selected: selected == kind,
            onSelected: (_) => onSelected(kind),
          ),
      ],
    );
  }
}

/// A quiet line that names the parent of a linked reminder.
class PlannerParentContext extends StatelessWidget {
  const PlannerParentContext({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          Symbols.link_rounded,
          size: AppSizes.iconSm,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            'For $title',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// The repeat chooser shown while creating an event.
class PlannerRepeatPicker extends StatelessWidget {
  const PlannerRepeatPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String?>(
      isExpanded: true,
      key: ValueKey('planner-repeat-$value'),
      initialValue: value,
      decoration: const InputDecoration(labelText: 'Repeat'),
      items: [
        for (final option in plannerRepeatOptions)
          DropdownMenuItem<String?>(value: option.$1, child: Text(option.$2)),
      ],
      onChanged: onChanged,
    );
  }
}

/// Inline form error: one safe sentence on an error-toned surface.
class PlannerFormError extends StatelessWidget {
  const PlannerFormError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey('planner-sheet-error'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Symbols.error_rounded,
            size: AppSizes.iconSm,
            color: colors.onErrorContainer,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
