import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Planner page: tasks, calendar, reminders, and appointments.
///
/// This is a stub implementation. Full planner domain functionality will be
/// added in a later phase. The page is an embedded shell tab, so the shell
/// owns the surrounding [Scaffold] and app bar.
class PlannerPage extends StatelessWidget {
  const PlannerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: const EmptyState(
          icon: Symbols.calendar_month_rounded,
          title: 'Planner',
          message:
              'Tasks, calendar, reminders, and appointments will appear here.',
        ),
      ),
    );
  }
}
