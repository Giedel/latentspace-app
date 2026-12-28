import '../../../core/database/app_database.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../services/assistant_intent.dart';

/// Ephemeral pre-approval work shown while a chat request is being prepared.
///
/// These labels are live-only UI state: they are never persisted and never
/// create an Agent Task or event. Each value maps to work that is actually
/// running at that moment.
enum PreApprovalProgress {
  understandingRequest,
  checkingAvailableFeatures,
  lookingThroughSavedInformation,
  planningSteps,
  thinking;

  String get label => switch (this) {
    PreApprovalProgress.understandingRequest =>
      'Understanding and answering your request...',
    PreApprovalProgress.checkingAvailableFeatures =>
      'Checking available features...',
    PreApprovalProgress.lookingThroughSavedInformation =>
      'Looking through your saved information...',
    PreApprovalProgress.planningSteps => 'Planning the steps...',
    PreApprovalProgress.thinking => 'Thinking...',
  };
}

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
    this.preApprovalProgress,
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

  /// Live-only progress for the preparation work of the current send.
  final PreApprovalProgress? preApprovalProgress;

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
    PreApprovalProgress? Function()? preApprovalProgress,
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
      preApprovalProgress: preApprovalProgress != null
          ? preApprovalProgress()
          : this.preApprovalProgress,
    );
  }
}
