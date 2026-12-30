import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/scheduling/event_details.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/event_colors.dart';
import '../utils/planner_display.dart';

/// The reminder choices of an event.
///
/// Whole days have no start time, so minutes before it make no sense there.
List<Duration> plannerLeadOptions({required bool allDay}) => [
  Duration.zero,
  if (!allDay) ...const [Duration(minutes: 10), Duration(hours: 1)],
  const Duration(days: 1),
];

/// Chooses how long before an event its reminder alerts, or none.
class PlannerLeadPicker extends StatelessWidget {
  const PlannerLeadPicker({
    super.key,
    required this.value,
    required this.allDay,
    required this.onChanged,
  });

  final Duration? value;
  final bool allDay;
  final ValueChanged<Duration?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final options = plannerLeadOptions(allDay: allDay);
    return DropdownButtonFormField<Duration?>(
      isExpanded: true,
      key: ValueKey('planner-lead-${value?.inMinutes}-$allDay'),
      initialValue: value,
      decoration: const InputDecoration(labelText: 'Reminder'),
      items: [
        const DropdownMenuItem(child: Text('No reminder')),
        for (final lead in [
          ...options,
          // The assistant can set any time before an event.
          if (value != null && !options.contains(value)) value!,
        ])
          DropdownMenuItem(
            value: lead,
            child: Text(plannerLeadLabel(lead, allDay: allDay)),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Chooses the colour of an event. Each colour has a name and the chosen one a
/// check mark, so it does not depend on telling colours apart.
class PlannerColorPicker extends StatelessWidget {
  const PlannerColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final EventColor? value;
  final ValueChanged<EventColor>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = value ?? EventColor.lavender;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Colour: ${eventColorLabel(selected)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Wrap(
          children: [
            for (final color in EventColor.values)
              Semantics(
                selected: color == selected,
                child: IconButton(
                  key: ValueKey('planner-color-${color.name}'),
                  tooltip: eventColorLabel(color),
                  constraints: const BoxConstraints(
                    minWidth: AppSizes.minTapTarget,
                    minHeight: AppSizes.minTapTarget,
                  ),
                  onPressed: onChanged == null ? null : () => onChanged!(color),
                  icon: CircleAvatar(
                    radius: AppSpacing.md,
                    backgroundColor: eventColorOf(context, color),
                    child: color == selected
                        ? Icon(
                            Symbols.check_rounded,
                            size: AppSizes.iconSm,
                            color: theme.colorScheme.surface,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
