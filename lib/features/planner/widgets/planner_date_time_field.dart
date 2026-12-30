import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/planner_providers.dart';
import '../utils/planner_display.dart';

/// A form field that opens the Material date and time pickers.
///
/// [value] is local time. Without one it shows [hint]; [allowClear] adds a
/// button that resets it to null. The pickers start from [value] or the
/// injected Planner clock, never the raw system time.
class PlannerDateTimeField extends ConsumerWidget {
  const PlannerDateTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.allowClear = false,
    this.hint = 'Not set',
    this.isDateOnly = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool allowClear;
  final String hint;

  /// Asks for a day without a time.
  final bool isDateOnly;

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final initial = value ?? ref.read(plannerClockProvider)();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !context.mounted) return;
    if (isDateOnly) return onChanged(date);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null) return;
    onChanged(
      DateTime(date.year, date.month, date.day, time.hour, time.minute),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final use24HourFormat = MediaQuery.alwaysUse24HourFormatOf(context);
    final display = value == null
        ? hint
        : isDateOnly
        ? plannerDateLabel(value!)
        : plannerDateTimeLabel(value!, use24HourFormat: use24HourFormat);

    return InkWell(
      onTap: () => _pick(context, ref),
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Symbols.calendar_today_rounded),
          suffixIcon: allowClear && value != null
              ? IconButton(
                  tooltip: 'Clear $label',
                  onPressed: () => onChanged(null),
                  icon: const Icon(Symbols.close_rounded),
                )
              : const Icon(Symbols.expand_more_rounded),
        ),
        child: Text(
          display,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: value == null
              ? Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                )
              : Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }
}
