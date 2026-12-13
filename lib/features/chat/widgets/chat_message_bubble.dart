import 'package:material_ui/material_ui.dart';

import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';

import 'package:material_symbols_icons/symbols.dart';

/// One persisted Chat message. Streaming text is passed separately because it
/// is not written to the database on every token.
///
/// User messages sit in a filled accent capsule on the right; assistant
/// messages are presented as open, editorial text with a small identity mark
/// on the left. This keeps long answers easy to read inside the sheet.
class ChatMessageBubble extends StatelessWidget {
  const ChatMessageBubble({
    super.key,
    required this.message,
    this.streamingContent,
    this.isStreaming = false,
  });

  final ConversationMessage message;
  final String? streamingContent;
  final bool isStreaming;

  bool get _isUser => message.role == ConversationRole.user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = streamingContent ?? message.content;
    final emptyStreaming = isStreaming && content.trim().isEmpty;
    final statusLabel = switch (message.status) {
      ConversationMessageStatus.cancelled => 'Cancelled',
      ConversationMessageStatus.failed => 'Failed',
      _ => null,
    };

    if (_isUser) {
      return _UserMessage(
        content: content,
        statusLabel: statusLabel,
        emptyStreaming: emptyStreaming,
      );
    }

    return _AssistantMessage(
      content: content,
      statusLabel: statusLabel,
      emptyStreaming: emptyStreaming,
      isStreaming: isStreaming,
      theme: theme,
      colors: colors,
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage({
    required this.content,
    required this.statusLabel,
    required this.emptyStreaming,
  });

  final String content;
  final String? statusLabel;
  final bool emptyStreaming;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Container(
          margin: const EdgeInsets.only(
            top: AppSpacing.sm,
            bottom: AppSpacing.sm,
            left: AppSpacing.xxl,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colors.primary, colors.secondary],
            ),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppRadius.xl),
              topRight: Radius.circular(AppRadius.xl),
              bottomLeft: Radius.circular(AppRadius.xl),
              bottomRight: Radius.circular(AppRadius.xs),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (emptyStreaming)
                Text(
                  'Thinking…',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onPrimary,
                  ),
                )
              else
                SelectableText(
                  content,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onPrimary,
                    height: 1.45,
                  ),
                ),
              if (statusLabel != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  statusLabel!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onPrimary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({
    required this.content,
    required this.statusLabel,
    required this.emptyStreaming,
    required this.isStreaming,
    required this.theme,
    required this.colors,
  });

  final String content;
  final String? statusLabel;
  final bool emptyStreaming;
  final bool isStreaming;
  final ThemeData theme;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: AppSpacing.sm,
        bottom: AppSpacing.md,
        right: AppSpacing.lg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.primary, colors.tertiary],
              ),
              borderRadius: BorderRadius.circular(AppRadius.xs),
            ),
            child: const Icon(
              Symbols.auto_awesome_rounded,
              size: 13,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LatentSpace',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    letterSpacing: 0.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (emptyStreaming)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.primary.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        'Thinking…',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  )
                else
                  SelectableText(
                    content,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      height: 1.5,
                    ),
                  ),
                if (isStreaming && !emptyStreaming) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Generating…',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.primary.withValues(alpha: 0.8),
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
                if (statusLabel != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    statusLabel!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
