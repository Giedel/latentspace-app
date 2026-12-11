import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';

import 'package:material_symbols_icons/symbols.dart';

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
          icon: Symbols.account_balance_rounded,
          title: 'Finances',
          message:
              'Available funds, expenses, budgets, and spending summaries '
              'will appear here.',
        ),
      ),
    );
  }
}
