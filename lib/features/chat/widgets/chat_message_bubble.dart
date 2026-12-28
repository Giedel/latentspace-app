import 'package:material_ui/material_ui.dart';

import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/theme/app_tokens.dart';

import '../../../shared/widgets/glint_text.dart';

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
    this.progressLabel,
    this.introduction = '',
    this.activity,
  });

  final ConversationMessage message;
  final String? streamingContent;

  /// Shown with a glint while there is no text yet, such as "Thinking…".
  final String? progressLabel;

  /// The part of the text said before [activity] started.
  final String introduction;

  /// The steps behind this message, shown between the first sentence and the
  /// outcome.
  final Widget? activity;

  bool get _isUser => message.role == ConversationRole.user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = streamingContent ?? message.content;
    final statusLabel = switch (message.status) {
      ConversationMessageStatus.cancelled => 'Cancelled',
      ConversationMessageStatus.failed => 'Failed',
      _ => null,
    };

    if (_isUser) {
      return _UserMessage(content: content, statusLabel: statusLabel);
    }

    final split = activity != null && content.startsWith(introduction)
        ? introduction.length
        : 0;
    return _AssistantMessage(
      // Kept on screen while the finished text is still being saved.
      introduction: activity != null && content.trim().isEmpty
          ? introduction
          : content.substring(0, split).trim(),
      activity: activity,
      content: content.substring(split).trim(),
      // The activity already says how it ended.
      statusLabel: activity == null ? statusLabel : null,
      progressLabel: activity == null && content.trim().isEmpty
          ? progressLabel
          : null,
      theme: theme,
      colors: colors,
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage({required this.content, required this.statusLabel});

  final String content;
  final String? statusLabel;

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
    required this.introduction,
    required this.activity,
    required this.content,
    required this.statusLabel,
    required this.progressLabel,
    required this.theme,
    required this.colors,
  });

  final String introduction;
  final Widget? activity;
  final String content;
  final String? statusLabel;
  final String? progressLabel;
  final ThemeData theme;
  final ColorScheme colors;

  Widget _text(String text) => SelectableText(
    text,
    style: theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurface,
      height: 1.5,
    ),
  );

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
                if (introduction.isNotEmpty) _text(introduction),
                ?activity,
                if (progressLabel case final label?)
                  GlintText(label, style: theme.textTheme.bodyMedium),
                // The steps belong to the sentence above, not to the outcome.
                if (activity != null && content.isNotEmpty)
                  const SizedBox(height: AppSpacing.lg),
                if (content.isNotEmpty) _text(content),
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
