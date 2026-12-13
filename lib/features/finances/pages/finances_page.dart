import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../chat/controllers/chat_controller.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';
import '../../shell/widgets/future_destination_view.dart';

/// Finances page: available funds, expenses, budgets, and spending summaries.
///
/// The domain functionality arrives in a later phase. This view introduces the
/// destination without simulating data or implying the feature is live.
class FinancesPage extends ConsumerWidget {
  const FinancesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void askAssistant() {
      ref.read(chatControllerProvider.notifier).startNewConversation();
      ref.read(assistantOverlayControllerProvider.notifier).open();
    }

    return FutureDestinationView(
      title: 'Finances',
      tagline: 'Clarity, not spreadsheets',
      description:
          'Available funds, expenses, budgets, and spending summaries will '
          'live here, giving you a clear picture without the clutter.',
      icon: Symbols.account_balance_wallet_rounded,
      onAsk: askAssistant,
      capabilities: const [
        FutureCapability(
          icon: Symbols.payments_rounded,
          title: 'Expenses',
          description: 'Record spending in a few effortless taps.',
        ),
        FutureCapability(
          icon: Symbols.savings_rounded,
          title: 'Budgets',
          description: 'Set intentions and watch them gently take shape.',
        ),
        FutureCapability(
          icon: Symbols.insights_rounded,
          title: 'Insights',
          description: 'Understand habits through plain-language summaries.',
        ),
      ],
    );
  }
}
