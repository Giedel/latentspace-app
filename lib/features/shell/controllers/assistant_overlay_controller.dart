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

  /// Opens the assistant as a compact floating toast, or expanded when
  /// reopening existing content such as a conversation.
  void open({bool expanded = false}) {
    state = expanded
        ? AssistantOverlayState.expanded
        : AssistantOverlayState.collapsed;
  }

  /// Cycles closed -> toast -> expanded -> toast.
  void toggle() {
    state = switch (state) {
      AssistantOverlayState.closed => AssistantOverlayState.collapsed,
      AssistantOverlayState.collapsed => AssistantOverlayState.expanded,
      AssistantOverlayState.expanded => AssistantOverlayState.collapsed,
    };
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
