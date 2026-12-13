import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/ai/agent/agent_status.dart';
import '../../../core/conversations/conversation_status.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/agent_status_display.dart';
import '../../../shared/widgets/app_surface.dart';
import '../../../shared/widgets/status_chip.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../../agent/widgets/understanding_review_card.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../chat/models/chat_state.dart';
import '../../chat/widgets/chat_activity_card.dart';
import '../../chat/widgets/chat_message_bubble.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'assistant_composer.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Conversation content of the global assistant overlay.
///
/// It is a thin view over the shared [ChatController]: normal chat messages,
/// agent activity, understanding review, permission prompts, errors, and
/// cancellation all live in the same conversation.
class AssistantOverlay extends ConsumerStatefulWidget {
  const AssistantOverlay({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  ConsumerState<AssistantOverlay> createState() => _AssistantOverlayState();
}

class _AssistantOverlayState extends ConsumerState<AssistantOverlay> {
  final ScrollController _scrollController = ScrollController();
  int _lastMessageCount = -1;
  int _lastEventCount = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatControllerProvider);
    final chat = ref.read(chatControllerProvider.notifier);
    ref.listen(
      chatControllerProvider.select((state) => state.agent.permissionRequest),
      (previous, next) {
        if (next != null) {
          ref.read(assistantOverlayControllerProvider.notifier).open();
        }
      },
    );
    _scheduleScroll(state);

    return Column(
      children: [
        _Header(
          title: state.title?.trim().isNotEmpty == true
              ? state.title!.trim()
              : 'Assistant',
          onNewChat: chat.startNewConversation,
          onClose: widget.onClose,
        ),
        if (state.errorMessage != null)
          _ErrorBanner(
            message: state.errorMessage!,
            onDismiss: chat.clearError,
          ),
        Expanded(child: _buildTimeline(state, chat)),
        if (state.agent.permissionRequest != null)
          _PermissionPrompt(
            request: state.agent.permissionRequest!,
            onResolve: chat.resolvePermission,
          ),
        const AssistantComposer(),
      ],
    );
  }

  Widget _buildTimeline(ChatState state, ChatController chat) {
    if (state.isLoadingConversation) {
      return const Center(child: CircularProgressIndicator());
    }

    final visibleMessages = state.messages
        .where((message) {
          final isAgentPlaceholder =
              state.hasActiveAgent &&
              message.status == ConversationMessageStatus.generating &&
              message.content.trim().isEmpty;
          return !isAgentPlaceholder;
        })
        .toList(growable: false);

    final showActivity = state.agent.phase != AgentSessionPhase.idle;
    final proposal = state.agent.proposal;

    if (visibleMessages.isEmpty && !showActivity && proposal == null) {
      return _EmptyAssistant(onSuggestion: (text) => chat.sendMessage(text));
    }

    return ListView(
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      children: [
        for (final message in visibleMessages)
          ChatMessageBubble(
            message: message,
            isStreaming: message.id == state.streamingMessageId,
            streamingContent: message.id == state.streamingMessageId
                ? state.streamingContent
                : null,
          ),
        if (proposal != null)
          UnderstandingReviewCard(
            proposal: proposal,
            onApprove: chat.approveUnderstanding,
            onCorrect: chat.correctUnderstanding,
          ),
        if (showActivity)
          ChatActivityCard(state: state.agent, onCancel: chat.cancelAgentTask),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  void _scheduleScroll(ChatState state) {
    final countChanged = state.messages.length != _lastMessageCount;
    final eventsChanged = state.agent.events.length != _lastEventCount;
    _lastMessageCount = state.messages.length;
    _lastEventCount = state.agent.events.length;
    if (!countChanged && !eventsChanged && !state.isGenerating) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (!countChanged && !eventsChanged && position.extentAfter > 120) {
        return;
      }
      _scrollController.animateTo(
        position.maxScrollExtent,
        duration: AppMotion.base,
        curve: AppMotion.standard,
      );
    });
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.onNewChat,
    required this.onClose,
  });

  final String title;
  final VoidCallback onNewChat;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.primary, colors.tertiary],
              ),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: const Icon(
              Symbols.auto_awesome_rounded,
              size: 17,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: AppMotion.base,
                  switchInCurve: AppMotion.standard,
                  switchOutCurve: AppMotion.exit,
                  child: Text(
                    title,
                    key: ValueKey(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'On-device assistant',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    letterSpacing: 0.2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'New chat',
            onPressed: onNewChat,
            icon: const Icon(
              Symbols.add_comment_rounded,
              size: AppSizes.iconMd,
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: onClose,
            icon: const Icon(Symbols.close_rounded, size: AppSizes.iconMd),
          ),
        ],
      ),
    );
  }
}

class _PermissionPrompt extends StatelessWidget {
  const _PermissionPrompt({required this.request, required this.onResolve});

  final ToolPermissionRequest request;
  final ValueChanged<ToolPermissionGrant> onResolve;

  bool get _canApproveForTask =>
      request.risk != ToolRisk.sensitive && request.risk != ToolRisk.external;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: colors.tertiaryContainer.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.tertiary.withValues(alpha: 0.22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Symbols.gpp_maybe_rounded,
                  size: AppSizes.iconMd,
                  color: colors.onTertiaryContainer,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Permission required',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                ),
                StatusChip(
                  label: toolRiskLabel(request.risk),
                  color: toolRiskColor(request.risk),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${request.toolName} · ${request.reason}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onTertiaryContainer.withValues(alpha: 0.85),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                TextButton(
                  onPressed: () => onResolve(ToolPermissionGrant.deny),
                  child: const Text('Deny'),
                ),
                OutlinedButton(
                  onPressed: () => onResolve(ToolPermissionGrant.allowOnce),
                  child: const Text('Allow once'),
                ),
                if (_canApproveForTask)
                  FilledButton(
                    onPressed: () =>
                        onResolve(ToolPermissionGrant.allowForTask),
                    child: const Text('Allow for task'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: colors.errorContainer.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Icon(
              Symbols.error_outline_rounded,
              size: AppSizes.iconSm,
              color: colors.onErrorContainer,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              onPressed: onDismiss,
              icon: Icon(
                Symbols.close_rounded,
                size: AppSizes.iconSm,
                color: colors.onErrorContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyAssistant extends StatelessWidget {
  const _EmptyAssistant({required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  static const _suggestions = [
    'What can you do?',
    'Plan my day',
    'Summarize a note',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.lg,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 88,
                  height: 88,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primary.withValues(alpha: 0.05),
                        ),
                      ),
                      Container(
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primary.withValues(alpha: 0.1),
                        ),
                      ),
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [colors.primary, colors.tertiary],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Symbols.auto_awesome_rounded,
                          size: 21,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text('How can I help?', style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Ask a question, or start an agent task to let me work '
                  'with your workspace.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final suggestion in _suggestions)
                      AppSurface(
                        tone: AppSurfaceTone.plain,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                          vertical: AppSpacing.md,
                        ),
                        radius: AppRadius.pill,
                        border: true,
                        onTap: () => onSuggestion(suggestion),
                        child: Text(
                          suggestion,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
