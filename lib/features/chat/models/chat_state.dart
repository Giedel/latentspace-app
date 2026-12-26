import '../../../core/database/app_database.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../services/assistant_intent.dart';

/// Immutable UI state for the unified Chat experience.
class ChatState {
  const ChatState({
    this.conversationId,
    this.title,
    this.messages = const [],
    this.isLoadingConversation = false,
    this.isGenerating = false,
    this.isStartingAgent = false,
    this.streamingMessageId,
    this.streamingContent,
    this.agent = const AgentTaskSessionState(),
    this.errorMessage,
    this.pendingIntent,
  });

  final String? conversationId;
  final String? title;
  final List<ConversationMessage> messages;
  final bool isLoadingConversation;

  /// Normal Chat inference is streaming.
  final bool isGenerating;

  /// An Agent Task is provisioning or running.
  final bool isStartingAgent;

  final String? streamingMessageId;
  final String? streamingContent;

  /// Live Agent Task state shown inside the conversation.
  final AgentTaskSessionState agent;

  final String? errorMessage;

  final AssistantIntent? pendingIntent;

  bool get hasActiveAgent => isStartingAgent || agent.phase.isActive;

  bool get isBusy => isGenerating || hasActiveAgent;

  ChatState copyWith({
    String? Function()? conversationId,
    String? Function()? title,
    List<ConversationMessage>? messages,
    bool? isLoadingConversation,
    bool? isGenerating,
    bool? isStartingAgent,
    String? Function()? streamingMessageId,
    String? Function()? streamingContent,
    AgentTaskSessionState? agent,
    String? Function()? errorMessage,
    AssistantIntent? Function()? pendingIntent,
  }) {
    return ChatState(
      conversationId: conversationId != null
          ? conversationId()
          : this.conversationId,
      title: title != null ? title() : this.title,
      messages: messages ?? this.messages,
      isLoadingConversation:
          isLoadingConversation ?? this.isLoadingConversation,
      isGenerating: isGenerating ?? this.isGenerating,
      isStartingAgent: isStartingAgent ?? this.isStartingAgent,
      streamingMessageId: streamingMessageId != null
          ? streamingMessageId()
          : this.streamingMessageId,
      streamingContent: streamingContent != null
          ? streamingContent()
          : this.streamingContent,
      agent: agent ?? this.agent,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
      pendingIntent: pendingIntent != null
          ? pendingIntent()
          : this.pendingIntent,
    );
  }
}
