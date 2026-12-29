import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_status.dart';
import '../../../core/conversations/conversation_status.dart';
import '../../../core/database/app_database.dart';
import '../models/chat_state.dart';
import '../providers/message_activity_provider.dart';
import 'activity_disclosure.dart';
import 'chat_message_bubble.dart';
import 'read_aloud_button.dart';

/// One message of the conversation together with the steps behind it.
class ConversationMessageView extends ConsumerWidget {
  const ConversationMessageView({
    super.key,
    required this.message,
    required this.state,
  });

  final ConversationMessage message;
  final ChatState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (message.role == ConversationRole.user) {
      return ChatMessageBubble(message: message);
    }
    final saved = ref.watch(messageActivityProvider(message.id)).value;
    final agent = state.agent;
    final isLive = agent.messageId == message.id && agent.phase.isActive;
    final isPending =
        state.isBusy && message.status == ConversationMessageStatus.generating;

    return ChatMessageBubble(
      message: message,
      streamingContent: message.id == state.streamingMessageId
          ? state.streamingContent
          : null,
      progressLabel: isPending
          ? state.preApprovalProgress?.label ?? 'Thinking…'
          : null,
      introduction: isLive ? agent.introduction : saved?.introduction ?? '',
      activity: isLive || saved != null
          ? ActivityDisclosure(
              label: isLive
                  ? liveActivityLabel(agent.phase)
                  : finishedActivityLabel(
                      saved!.status,
                      saved.toolCalls,
                      elapsed: saved.workedSince(message.createdAt),
                    ),
              isWorking:
                  isLive || AgentTaskStatus.active.contains(saved?.status),
              events: saved?.events ?? const [],
              toolCalls: saved?.toolCalls ?? const [],
            )
          : null,
      footer:
          message.status == ConversationMessageStatus.completed &&
              message.content.trim().isNotEmpty
          ? ReadAloudButton(messageId: message.id, text: message.content)
          : null,
    );
  }
}
