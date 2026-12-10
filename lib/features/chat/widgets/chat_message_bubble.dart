import 'package:material_ui/material_ui.dart';

import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';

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
    final content = streamingContent ?? message.content;
    final emptyStreaming = isStreaming && content.trim().isEmpty;
    final statusLabel = switch (message.status) {
      ConversationMessageStatus.cancelled => 'Cancelled',
      ConversationMessageStatus.failed => 'Failed',
      _ => null,
    };

    return Align(
      alignment: _isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: _isUser
                ? theme.colorScheme.primaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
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
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text('Thinking…', style: theme.textTheme.bodyMedium),
                  ],
                )
              else
                SelectableText(content, style: theme.textTheme.bodyMedium),
              if (isStreaming && !emptyStreaming) ...[
                const SizedBox(height: 6),
                Text(
                  'Generating…',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (statusLabel != null) ...[
                const SizedBox(height: 4),
                Text(
                  statusLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.error,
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
