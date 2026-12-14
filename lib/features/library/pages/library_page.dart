import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../chat/controllers/chat_controller.dart';
import '../../shell/controllers/assistant_overlay_controller.dart';
import '../../shell/widgets/future_destination_view.dart';

/// Library page: notes, saved information, documents, and personal knowledge.
///
/// The domain functionality arrives in a later phase. This view introduces the
/// destination without simulating data or implying the feature is live.
class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void askAssistant() {
      ref.read(chatControllerProvider.notifier).startNewConversation();
      ref.read(assistantOverlayControllerProvider.notifier).open();
    }

    return FutureDestinationView(
      title: 'Library',
      tagline: 'Your own quiet archive',
      description:
          'Notes, saved information, documents, and personal knowledge will '
          'gather here, ready to be found again when you need them.',
      icon: Symbols.folder_rounded,
      onAsk: askAssistant,
      capabilities: const [
        FutureCapability(
          icon: Symbols.note_stack_rounded,
          title: 'Notes',
          description: 'Capture thoughts naturally and keep them organized.',
        ),
        FutureCapability(
          icon: Symbols.bookmark_rounded,
          title: 'Saved information',
          description: 'The details worth keeping, close at hand.',
        ),
        FutureCapability(
          icon: Symbols.search_rounded,
          title: 'Recall',
          description: 'Find what you saved from a half-remembered phrase.',
        ),
      ],
    );
  }
}
