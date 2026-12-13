import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../chat/controllers/chat_controller.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';
import '../../shell/widgets/future_destination_view.dart';

/// Planner page: tasks, calendar, reminders, and appointments.
///
/// The domain functionality arrives in a later phase. This view introduces the
/// destination without simulating data or implying the feature is live.
class PlannerPage extends ConsumerWidget {
  const PlannerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void askAssistant() {
      ref.read(chatControllerProvider.notifier).startNewConversation();
      ref.read(assistantOverlayControllerProvider.notifier).open();
    }

    return FutureDestinationView(
      title: 'Planner',
      tagline: 'Time, held lightly',
      description:
          'A quiet place for tasks, calendar events, reminders, and the shape '
          'of your day. The assistant will help you plan around what matters.',
      icon: Symbols.calendar_month_rounded,
      onAsk: askAssistant,
      capabilities: const [
        FutureCapability(
          icon: Symbols.checklist_rounded,
          title: 'Tasks',
          description: 'Personal to-dos that stay in one calm list.',
        ),
        FutureCapability(
          icon: Symbols.event_rounded,
          title: 'Calendar',
          description: 'Appointments and events, organized without noise.',
        ),
        FutureCapability(
          icon: Symbols.notifications_active_rounded,
          title: 'Reminders',
          description: 'Gentle nudges before something slips away.',
        ),
      ],
    );
  }
}
