import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Visibility states of the global assistant overlay.
enum AssistantOverlayState {
  closed,
  collapsed,
  expanded;

  bool get isOpen => this != AssistantOverlayState.closed;
}

/// Owns the assistant overlay's visibility and size state.
///
/// Conversation state deliberately lives in `ChatController`, not here, so
/// collapsing or closing the overlay never discards the conversation.
class AssistantOverlayController extends Notifier<AssistantOverlayState> {
  @override
  AssistantOverlayState build() {
    return AssistantOverlayState.closed;
  }

  /// Opens the overlay in its expanded state.
  void open() {
    state = AssistantOverlayState.expanded;
  }

  /// Expands when collapsed/closed, collapses when expanded.
  void toggle() {
    state = state == AssistantOverlayState.expanded
        ? AssistantOverlayState.collapsed
        : AssistantOverlayState.expanded;
  }

  void expand() {
    state = AssistantOverlayState.expanded;
  }

  void collapse() {
    state = AssistantOverlayState.collapsed;
  }

  void close() {
    state = AssistantOverlayState.closed;
  }
}

final assistantOverlayControllerProvider =
    NotifierProvider<AssistantOverlayController, AssistantOverlayState>(
  AssistantOverlayController.new,
);
