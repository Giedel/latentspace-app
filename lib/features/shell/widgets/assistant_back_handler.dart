import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../chat/controllers/voice_conversation_controller.dart';
import '../controllers/assistant_overlay_controller.dart';

/// Tells Android whether the app wants the next Back gesture.
///
/// Android only sends Back to Flutter after the app asks for it. The navigator
/// asks when a page can be popped; an open assistant panel needs it too, even
/// on the first page.
class AssistantBackController {
  bool _pageCanPop = false;
  bool _panelIsOpen = false;
  bool _isTalking = false;

  bool onNavigationNotification(NavigationNotification notification) {
    _pageCanPop = notification.canHandlePop;
    _update();
    return true;
  }

  void panelChanged({required bool isOpen}) {
    _panelIsOpen = isOpen;
    _update();
  }

  void conversationChanged({required bool isOpen}) {
    _isTalking = isOpen;
    _update();
  }

  void _update() {
    switch (WidgetsBinding.instance.lifecycleState) {
      case null || AppLifecycleState.detached:
        // The engine is not ready to receive this; the next change repeats it.
        return;
      case _:
        SystemNavigator.setFrameworkHandlesBack(
          _pageCanPop || _panelIsOpen || _isTalking,
        );
    }
  }
}

final assistantBackControllerProvider = Provider<AssistantBackController>(
  (ref) => AssistantBackController(),
);

/// Lets Back close an open assistant panel before it reaches any page.
///
/// The panel sits beside the root navigator, so routes cannot handle Back for
/// it. Back is offered to observers in the order they were added, so this has
/// to be above the `MaterialApp`, whose own observer pops the current page.
class AssistantBackHandler extends ConsumerStatefulWidget {
  const AssistantBackHandler({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AssistantBackHandler> createState() =>
      _AssistantBackHandlerState();
}

class _AssistantBackHandlerState extends ConsumerState<AssistantBackHandler>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    // The conversation covers the panel, so it goes first.
    if (ref.read(voiceConversationControllerProvider).isOpen) {
      await ref.read(voiceConversationControllerProvider.notifier).close();
      return true;
    }
    if (!ref.read(assistantOverlayControllerProvider).isOpen) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(assistantOverlayControllerProvider.notifier).close();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      assistantOverlayControllerProvider,
      (_, next) => ref
          .read(assistantBackControllerProvider)
          .panelChanged(isOpen: next.isOpen),
    );
    ref.listen(
      voiceConversationControllerProvider.select((state) => state.isOpen),
      (_, isOpen) => ref
          .read(assistantBackControllerProvider)
          .conversationChanged(isOpen: isOpen),
    );
    return widget.child;
  }
}
