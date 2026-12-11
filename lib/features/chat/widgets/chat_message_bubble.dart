import 'package:material_ui/material_ui.dart';

import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';

/// One persisted Chat message. Streaming text is passed separately because it
/// is not written to the database on every token.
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

    final bubbleColor = _isUser
        ? colors.primary
        : colors.surfaceContainerHighest.withValues(alpha: 0.45);
    final textColor = _isUser ? colors.onPrimary : colors.onSurface;

    return Align(
      alignment: _isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(AppRadius.xl),
              topRight: const Radius.circular(AppRadius.xl),
              bottomLeft: Radius.circular(
                _isUser ? AppRadius.xl : AppRadius.xs,
              ),
              bottomRight: Radius.circular(
                _isUser ? AppRadius.xs : AppRadius.xl,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: _isUser
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (emptyStreaming)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'Thinking…',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: textColor,
                      ),
                    ),
                  ],
                )
              else
                SelectableText(
                  content,
                  style: theme.textTheme.bodyMedium?.copyWith(color: textColor),
                ),
              if (isStreaming && !emptyStreaming) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Generating…',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: textColor.withValues(alpha: 0.6),
                  ),
                ),
              ],
              if (statusLabel != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  statusLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: _isUser ? textColor : colors.error,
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
