import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/agent_runner_models.dart';
import '../../../core/conversations/conversation_status.dart';
import '../../agent/models/agent_task_session_state.dart';
import '../../agent/widgets/tool_permission_dialog.dart';
import '../../agent/widgets/understanding_review_card.dart';
import '../controllers/chat_controller.dart';
import '../models/chat_state.dart';
import '../widgets/chat_activity_card.dart';
import '../widgets/chat_message_bubble.dart';

/// Unified Chat screen. Normal messages use the local model directly; explicit
/// Agent Tasks reuse the existing task engine and live inside the conversation.
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key, this.conversationId});

  final String? conversationId;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _permissionDialogVisible = false;
  int _lastMessageCount = -1;
  int _lastEventCount = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = ref.read(chatControllerProvider.notifier);
      final id = widget.conversationId;
      if (id == null) {
        controller.startNewConversation();
      } else {
        controller.openConversation(id);
      }
    });
  }

  @override
  void dispose() {
    _composer.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatControllerProvider);
    final chat = ref.read(chatControllerProvider.notifier);
    _maybeShowPermissionDialog(state, chat);
    _scheduleScroll(state);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          state.title?.trim().isNotEmpty == true
              ? state.title!.trim()
              : 'New chat',
        ),
        actions: [
          IconButton(
            tooltip: 'New chat',
            onPressed: () => chat.startNewConversation(),
            icon: const Icon(Icons.add_comment_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'rename') _showRenameDialog(chat, state);
              if (value == 'delete') _confirmDelete(chat);
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'rename', child: Text('Rename chat')),
              PopupMenuItem(
                value: 'delete',
                enabled: state.conversationId != null,
                child: const Text('Delete chat'),
              ),
            ],
          ),
        ],
      ),
      drawer: _ChatDrawer(onSelect: (id) => chat.openConversation(id)),
      body: Column(
        children: [
          if (state.errorMessage != null)
            _ErrorBanner(
              message: state.errorMessage!,
              onDismiss: chat.clearError,
            ),
          Expanded(child: _buildTimeline(state, chat)),
          _Composer(
            controller: _composer,
            state: state,
            onSend: () => _send(chat),
            onStartAgent: () => _startAgentTask(chat),
            onStop: state.isGenerating ? chat.cancelChat : chat.cancelAgentTask,
          ),
        ],
      ),
    );
  }

  Future<void> _send(ChatController chat) async {
    final text = _composer.text.trim();
    if (text.isEmpty || (ref.read(chatControllerProvider).isBusy)) return;
    await chat.sendMessage(text);
    if (!mounted) return;
    _composer.clear();
  }

  Future<void> _startAgentTask(ChatController chat) async {
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    if (ref.read(chatControllerProvider).isBusy) return;

    var enableFilesystem = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Start Agent Task'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow workspace file access'),
                subtitle: const Text(
                  'Lets this task read and change files in the development '
                  'workspace. Destructive actions still follow your permission '
                  'mode.',
                ),
                value: enableFilesystem,
                onChanged: (value) =>
                    setDialogState(() => enableFilesystem = value),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Start'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    _composer.clear();
    unawaited(chat.startAgentTask(text, enableFilesystem: enableFilesystem));
  }

  void _maybeShowPermissionDialog(ChatState state, ChatController chat) {
    final request = state.agent.permissionRequest;
    if (request == null || _permissionDialogVisible) return;
    _permissionDialogVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _permissionDialogVisible = false;
        return;
      }
      final grant = await showToolPermissionDialog(context, request);
      _permissionDialogVisible = false;
      chat.resolvePermission(grant ?? ToolPermissionGrant.deny);
    });
  }

  Future<void> _showRenameDialog(ChatController chat, ChatState state) async {
    if (state.conversationId == null) return;
    final controller = TextEditingController(text: state.title ?? '');
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename chat'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.isEmpty) return;
    await chat.renameConversation(title);
  }

  Future<void> _confirmDelete(ChatController chat) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this chat?'),
        content: const Text(
          'The conversation will be hidden from Chat. This does not remove '
          'Agent Task history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) await chat.deleteConversation();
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
      return const _EmptyChat();
    }

    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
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
            selectedTools: state.agent.selectedTools,
            onToggleTool: chat.toggleToolSelection,
            onApprove: chat.approveUnderstanding,
            onCorrect: chat.correctUnderstanding,
          ),
        if (showActivity)
          ChatActivityCard(state: state.agent, onCancel: chat.cancelAgentTask),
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
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }
}

class _ChatDrawer extends ConsumerWidget {
  const _ChatDrawer({required this.onSelect});

  final void Function(String conversationId) onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.read(chatControllerProvider.notifier);
    final conversations = ref.watch(conversationListProvider);

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.add_comment_outlined),
              title: const Text('New chat'),
              onTap: () {
                Navigator.of(context).pop();
                chat.startNewConversation();
              },
            ),
            const Divider(),
            Expanded(
              child: conversations.when(
                data: (items) {
                  if (items.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No conversations yet.'),
                    );
                  }
                  return ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final conversation = items[index];
                      return ListTile(
                        leading: const Icon(Icons.chat_bubble_outline),
                        title: Text(
                          conversation.title?.trim().isNotEmpty == true
                              ? conversation.title!.trim()
                              : 'New chat',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          onSelect(conversation.id);
                        },
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('$error'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.state,
    required this.onSend,
    required this.onStartAgent,
    required this.onStop,
  });

  final TextEditingController controller;
  final ChatState state;
  final VoidCallback onSend;
  final VoidCallback onStartAgent;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = state.isBusy;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Message',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Start Agent Task',
            onPressed: busy ? null : onStartAgent,
            icon: const Icon(Icons.smart_toy_outlined),
          ),
          const SizedBox(width: 8),
          if (busy)
            IconButton.filled(
              tooltip: 'Stop',
              onPressed: onStop,
              icon: const Icon(Icons.stop),
            )
          else
            IconButton.filled(
              tooltip: 'Send',
              onPressed: onSend,
              icon: const Icon(Icons.arrow_upward),
            ),
        ],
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
    return Material(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(
              Icons.error_outline,
              color: theme.colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              onPressed: onDismiss,
              icon: Icon(
                Icons.close,
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.forum_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('Start a conversation', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Ask the local model anything. For file actions, start an '
              'Agent Task explicitly.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
