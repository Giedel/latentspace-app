import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../../agent/widgets/understanding_review_card.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../chat/controllers/voice_conversation_controller.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'permission_prompt_card.dart';
import 'voice_orb.dart';
import 'language_download_button.dart';

/// The whole screen during a voice conversation. Takes no space otherwise.
class VoiceConversationView extends ConsumerWidget {
  const VoiceConversationView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOpen = ref.watch(
      voiceConversationControllerProvider.select((state) => state.isOpen),
    );
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.slow,
      switchInCurve: AppMotion.emphasized,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          // Grows out of the button that was held.
          alignment: Alignment.bottomCenter,
          scale: Tween<double>(begin: 0.92, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: isOpen ? const _Conversation() : const SizedBox.shrink(),
    );
  }
}

class _Conversation extends ConsumerStatefulWidget {
  const _Conversation();

  @override
  ConsumerState<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<_Conversation> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = ref.watch(voiceConversationControllerProvider);
    final conversation = ref.read(voiceConversationControllerProvider.notifier);
    final (request, proposal) = ref.watch(
      chatControllerProvider.select(
        (chat) => (chat.agent.permissionRequest, chat.agent.proposal),
      ),
    );
    final chat = ref.read(chatControllerProvider.notifier);
    final hasEnded = state.phase == VoiceConversationPhase.ended;
    final canInterrupt =
        state.phase == VoiceConversationPhase.speaking ||
        state.phase == VoiceConversationPhase.thinking;

    void showChat() {
      unawaited(conversation.close());
      ref.read(assistantOverlayControllerProvider.notifier).open();
    }

    return Material(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.35),
            radius: 1.1,
            colors: [
              colors.primary.withValues(alpha: 0.16),
              colors.surface.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.maxContentWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              VoiceOrb(
                                phase: state.phase,
                                isMuted: state.isMuted,
                                onTap: canInterrupt
                                    ? conversation.interrupt
                                    : null,
                              ),
                              const SizedBox(height: AppSpacing.xxl),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  _statusOf(state),
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleLarge,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                _hintFor(state),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xl),
                              if (state.problem case final problem?) ...[
                                Text(
                                  problem,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: state.canDownloadLanguage
                                        ? colors.onSurfaceVariant
                                        : colors.error,
                                  ),
                                ),
                                if (state.canDownloadLanguage) ...const [
                                  SizedBox(height: AppSpacing.sm),
                                  LanguageDownloadButton(),
                                ],
                              ] else
                                Text(
                                  state.speaking.isNotEmpty
                                      ? state.speaking
                                      : state.heard,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: state.speaking.isNotEmpty
                                        ? colors.onSurface
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (proposal != null)
                      Flexible(
                        child: SingleChildScrollView(
                          child: UnderstandingReviewCard(
                            proposal: proposal,
                            onApprove: chat.approveUnderstanding,
                            onCorrect: chat.correctUnderstanding,
                          ),
                        ),
                      ),
                    if (request != null)
                      Flexible(
                        child: SingleChildScrollView(
                          child: PermissionPromptCard(
                            request: request,
                            onResolve: chat.resolvePermission,
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        if (hasEnded)
                          _Control(
                            tooltip: 'Try again',
                            icon: Symbols.refresh_rounded,
                            onPressed: () => unawaited(conversation.retry()),
                          )
                        else
                          _Control(
                            tooltip: state.isMuted
                                ? 'Turn microphone on'
                                : 'Turn microphone off',
                            icon: state.isMuted
                                ? Symbols.mic_off_rounded
                                : Symbols.mic_rounded,
                            isActive: state.isMuted,
                            onPressed: conversation.toggleMute,
                          ),
                        _Control(
                          tooltip: 'End conversation',
                          icon: Symbols.call_end_rounded,
                          background: colors.error,
                          foreground: colors.onError,
                          size: AppSpacing.huge,
                          onPressed: () => unawaited(conversation.close()),
                        ),
                        _Control(
                          tooltip: 'Show chat',
                          icon: Symbols.chat_bubble_rounded,
                          onPressed: showChat,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _statusOf(VoiceConversationState state) {
    if (state.isMuted && state.phase == VoiceConversationPhase.listening) {
      return 'Microphone off';
    }
    return switch (state.phase) {
      VoiceConversationPhase.connecting => 'One moment…',
      VoiceConversationPhase.listening => "I'm listening",
      VoiceConversationPhase.thinking => 'Thinking…',
      VoiceConversationPhase.speaking => 'Speaking',
      VoiceConversationPhase.ended => 'Conversation ended',
    };
  }

  static String _hintFor(VoiceConversationState state) => switch (state.phase) {
    _ when state.isMuted => 'Turn the microphone on to talk',
    VoiceConversationPhase.listening => 'Just start talking',
    VoiceConversationPhase.thinking || VoiceConversationPhase.speaking =>
      state.isInterruptible ? 'Talk or tap to interrupt' : 'Tap to interrupt',
    _ => '',
  };
}

class _Control extends StatelessWidget {
  const _Control({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.background,
    this.foreground,
    this.isActive = false,
    this.size = 56,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? background;
  final Color? foreground;
  final bool isActive;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: Size.square(size),
        backgroundColor:
            background ??
            (isActive ? colors.primary : colors.surfaceContainerHighest),
      ),
      icon: AppRoundedIcon(
        icon,
        filled: true,
        color: foreground ?? (isActive ? colors.onPrimary : colors.onSurface),
      ),
    );
  }
}
