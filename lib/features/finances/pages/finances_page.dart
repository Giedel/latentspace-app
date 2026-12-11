import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';

/// Finances page: available funds, expenses, budgets, and spending summaries.
///
/// This is a stub implementation. Full finances domain functionality will be
/// added in a later phase. The page is an embedded shell tab, so the shell
/// owns the surrounding [Scaffold] and app bar.
class FinancesPage extends StatelessWidget {
  const FinancesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: const EmptyState(
          icon: Icons.account_balance_outlined,
          title: 'Finances',
          message:
              'Available funds, expenses, budgets, and spending summaries '
              'will appear here.',
        ),
      ),
    );
  }
}
