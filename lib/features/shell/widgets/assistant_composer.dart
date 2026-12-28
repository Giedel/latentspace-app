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
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!mounted || _focused == _focusNode.hasFocus) return;
    setState(() => _focused = _focusNode.hasFocus);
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
    // Checked first: a task started from a message also counts as generating.
    if (state.hasActiveAgent) {
      unawaited(chat.cancelAgentTask());
    } else if (state.isGenerating) {
      unawaited(chat.cancelChat());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = ref.watch(chatControllerProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: AnimatedContainer(
        duration: AppMotion.base,
        curve: AppMotion.standard,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(AppRadius.xxl),
          border: Border.all(
            color: _focused
                ? colors.primary.withValues(alpha: 0.35)
                : colors.outlineVariant.withValues(alpha: 0.25),
            width: 1.2,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Tooltip(
              message: 'Start Agent Task',
              child: Material(
                color: colors.primary.withValues(alpha: 0.1),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: state.isBusy ? null : _startAgentTask,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(
                      Symbols.smart_toy_rounded,
                      size: AppSizes.iconMd,
                      color: state.isBusy
                          ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                          : colors.primary,
                    ),
                  ),
                ),
              ),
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
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.md,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            AnimatedSwitcher(
              duration: AppMotion.fast,
              switchInCurve: AppMotion.standard,
              switchOutCurve: AppMotion.exit,
              child: state.isBusy
                  ? _CircleAction(
                      key: const ValueKey('stop'),
                      tooltip: 'Stop',
                      background: colors.surfaceContainerLowest,
                      foreground: colors.error,
                      icon: Symbols.stop_rounded,
                      onPressed: _stop,
                    )
                  : _CircleAction(
                      key: const ValueKey('send'),
                      tooltip: 'Send',
                      background: colors.primary,
                      foreground: colors.onPrimary,
                      icon: Symbols.arrow_upward_rounded,
                      onPressed: _send,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    super.key,
    required this.tooltip,
    required this.background,
    required this.foreground,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Color background;
  final Color foreground;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: AppSizes.iconMd, color: foreground),
          ),
        ),
      ),
    );
  }
}
