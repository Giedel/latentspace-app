import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../chat/widgets/agent_task_start_dialog.dart';

import 'package:material_symbols_icons/symbols.dart';

/// Composer for assistant messages at the bottom of the assistant overlay.
///
/// It sends through the shared [ChatController]: plain messages start normal
/// inference, the agent action starts an Agent Task in the same conversation,
/// and the stop action cancels whichever operation is active.
class AssistantComposer extends ConsumerStatefulWidget {
  const AssistantComposer({super.key});

  @override
  ConsumerState<AssistantComposer> createState() => _AssistantComposerState();
}

class _AssistantComposerState extends ConsumerState<AssistantComposer> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final chat = ref.read(chatControllerProvider.notifier);
    if (ref.read(chatControllerProvider).isBusy) return;
    await chat.sendMessage(text);
    if (!mounted) return;
    _textController.clear();
  }

  Future<void> _startAgentTask() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    if (ref.read(chatControllerProvider).isBusy) return;

    final enableFilesystem = await showAgentTaskStartDialog(context, text);
    if (enableFilesystem == null || !mounted) return;

    _textController.clear();
    _focusNode.unfocus();
    unawaited(
      ref
          .read(chatControllerProvider.notifier)
          .startAgentTask(text, enableFilesystem: enableFilesystem),
    );
  }

  void _stop() {
    final state = ref.read(chatControllerProvider);
    final chat = ref.read(chatControllerProvider.notifier);
    if (state.isGenerating) {
      unawaited(chat.cancelChat());
    } else if (state.hasActiveAgent) {
      unawaited(chat.cancelAgentTask());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(chatControllerProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.xs),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.55,
          ),
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Start Agent Task',
              onPressed: state.isBusy ? null : _startAgentTask,
              icon: const Icon(Symbols.smart_toy_rounded),
            ),
            Expanded(
              child: TextField(
                controller: _textController,
                focusNode: _focusNode,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  hintText: 'Message',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            if (state.isBusy)
              IconButton.filled(
                tooltip: 'Stop',
                onPressed: _stop,
                icon: const Icon(Symbols.stop_rounded),
              )
            else
              IconButton.filled(
                tooltip: 'Send',
                onPressed: _send,
                icon: const Icon(Symbols.arrow_upward_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
