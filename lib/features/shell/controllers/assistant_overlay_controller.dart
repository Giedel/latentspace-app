import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Visibility states of the global assistant overlay.
enum AssistantOverlayState {
  closed,
  open;

  bool get isOpen => this == AssistantOverlayState.open;
}

/// Owns the assistant overlay's visibility.
///
/// Conversation state deliberately lives in `ChatController`, not here, so
/// closing the overlay never discards the conversation.
class AssistantOverlayController extends Notifier<AssistantOverlayState> {
  @override
  AssistantOverlayState build() {
    return AssistantOverlayState.closed;
  }

  void open() {
    state = AssistantOverlayState.open;
  }

  void close() {
    state = AssistantOverlayState.closed;
  }

  void toggle() {
    state = state == AssistantOverlayState.open
        ? AssistantOverlayState.closed
        : AssistantOverlayState.open;
  }
}

final assistantOverlayControllerProvider =
    NotifierProvider<AssistantOverlayController, AssistantOverlayState>(
      AssistantOverlayController.new,
    );
