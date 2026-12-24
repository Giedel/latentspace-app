import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../../../core/memory/memory_models.dart';
import '../../../core/memory/memory_retriever.dart';

/// Builds the single local-model prompt for normal Chat turns.
///
/// Chat is intentionally tool-free. Users who need file or agent actions start
/// an Agent Task explicitly, so the model is told not to claim tool access.
class ChatPromptBuilder {
  const ChatPromptBuilder();

  String build({
    required List<ConversationMessage> context,
    required String userMessage,
    List<MemoryHit> relevantMemories = const [],
  }) {
    final buffer = StringBuffer()
      ..writeln(
        'You are the local assistant inside LatentSpace. Answer clearly and '
        'concisely. You cannot run tools or access files in this chat. If the '
        'request needs file actions, explain that an Agent Task must be '
        'started explicitly.',
      );

    if (relevantMemories.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(MemoryRetriever.formatForPrompt(relevantMemories));
    }

    buffer
      ..writeln()
      ..writeln('Conversation:');

    for (final message in context) {
      if (message.status != ConversationMessageStatus.completed) continue;
      if (message.content.trim().isEmpty) continue;
      final label = message.role == ConversationRole.user
          ? 'User'
          : 'Assistant';
      buffer.writeln('$label: ${message.content.trim()}');
    }

    final last = context.isEmpty ? null : context.last;
    if (last == null ||
        last.role != ConversationRole.user ||
        last.content.trim() != userMessage.trim()) {
      buffer.writeln('User: ${userMessage.trim()}');
    }

    buffer.writeln('Assistant:');
    return buffer.toString();
  }
}
