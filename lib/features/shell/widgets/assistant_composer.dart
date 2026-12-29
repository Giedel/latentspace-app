import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/agent/attached_text.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../shared/app_haptics.dart';
import '../../../shared/widgets/app_rounded_icon.dart';
import '../../../shared/widgets/glint_text.dart';
import '../../chat/controllers/chat_controller.dart';
import '../../chat/controllers/read_aloud_controller.dart';
import '../../chat/controllers/voice_input_controller.dart';
import '../../settings/controllers/voice_command_controller.dart';
import '../controllers/assistant_overlay_controller.dart';
import 'language_download_button.dart';

/// Composer for assistant messages at the bottom of the assistant overlay.
///
/// It sends through the shared [ChatController]: plain messages start normal
/// inference, the agent action starts an Agent Task in the same conversation,
/// and the stop action cancels whichever operation is active. With an empty
/// field, a message can be spoken instead, if the device recognizes speech
/// offline.
class AssistantComposer extends ConsumerStatefulWidget {
  const AssistantComposer({super.key});

  @override
  ConsumerState<AssistantComposer> createState() => _AssistantComposerState();
}

class _AssistantComposerState extends ConsumerState<AssistantComposer> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  /// Whether the next message may use workspace files. Off again once sent, so
  /// access is always given for one request.
  bool _useFiles = false;

  /// For the next message only.
  AttachedText? _attachment;
  String? _attachmentProblem;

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
    final attachment = _attachment;
    final useFiles = _useFiles;
    setState(() {
      _useFiles = false;
      _attachment = null;
      _attachmentProblem = null;
    });
    if (useFiles) {
      _textController.clear();
      unawaited(
        chat.startAgentTask(
          text,
          enableFilesystem: true,
          attachment: attachment,
        ),
      );
      return;
    }
    await chat.sendMessage(text, attachment: attachment);
    if (!mounted) return;
    _textController.clear();
  }

  Future<void> _attach() async {
    ref.read(voiceInputControllerProvider.notifier).clearProblem();
    setState(() => _attachmentProblem = null);
    AttachedText? attachment;
    String? problem;
    try {
      attachment = await ref
          .read(fileChooserProvider)
          .choose(AttachedText.read);
    } on AttachmentException catch (error) {
      problem = switch (error.problem) {
        AttachmentProblem.tooLarge =>
          'That file is too large. Text files up to 1 MB can be attached.',
        AttachmentProblem.notText =>
          'Only plain text files can be attached, such as .txt, .md or .csv.',
        AttachmentProblem.empty => 'That file has no text in it.',
        AttachmentProblem.unreadable =>
          'The file could not be read. Please try again.',
      };
    } catch (error) {
      debugPrint('File picker failed: ${error.runtimeType}');
      problem = 'The file could not be opened. Please try again.';
    }
    if (!mounted) return;
    setState(() {
      // Cancelling keeps the file that was attached before.
      _attachment = attachment ?? _attachment;
      _attachmentProblem = problem;
    });
  }

  /// Puts the spoken words into the field, where the user can correct them.
  /// They are only sent at once when the user chose that in the settings.
  Future<void> _listen() async {
    _focusNode.unfocus();
    unawaited(AppHaptics.listening());
    final text = await ref.read(voiceInputControllerProvider.notifier).listen();
    if (!mounted) return;
    _textController.value = TextEditingValue(
      text: text ?? '',
      selection: TextSelection.collapsed(offset: text?.length ?? 0),
    );
    if (text == null) return;
    unawaited(AppHaptics.listening());
    if (ref.read(voiceCommandControllerProvider).value ?? false) await _send();
  }

  /// Nothing may listen or speak behind a closed panel.
  void _onPanelChanged(AssistantOverlayState? _, AssistantOverlayState panel) {
    if (panel.isOpen) return;
    unawaited(ref.read(voiceInputControllerProvider.notifier).cancel());
    unawaited(ref.read(readAloudControllerProvider.notifier).stop());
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
    final voice = ref.watch(voiceInputControllerProvider);
    final canSpeak = ref.watch(canSpeakMessageProvider).value ?? false;
    // Kept loaded, so that the choice is known when the user stops talking.
    ref.watch(voiceCommandControllerProvider);
    ref.listen(assistantOverlayControllerProvider, _onPanelChanged);
    ref.listen(voiceInputControllerProvider, (_, next) {
      if (next.isListening) _textController.text = next.heard;
    });
    final voiceController = ref.read(voiceInputControllerProvider.notifier);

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
            color: _focused || voice.isListening
                ? colors.primary.withValues(alpha: 0.35)
                : colors.outlineVariant.withValues(alpha: 0.25),
            width: 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (voice.problem ?? _attachmentProblem case final problem?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    problem,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: voice.canDownloadLanguage
                          ? colors.onSurfaceVariant
                          : colors.error,
                    ),
                  ),
                ),
              ),
            if (voice.canDownloadLanguage)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: LanguageDownloadButton(),
                ),
              ),
            if (_useFiles || _attachment != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  AppSpacing.xs,
                  AppSpacing.sm,
                  0,
                ),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    if (_attachment case final attachment?)
                      _MessageExtra(
                        icon: Symbols.description_rounded,
                        label: attachment.isCut
                            ? '${attachment.name} · beginning only'
                            : attachment.name,
                        onRemove: () => setState(() => _attachment = null),
                      ),
                    if (_useFiles)
                      _MessageExtra(
                        icon: Symbols.folder_open_rounded,
                        label: 'Workspace files',
                        onRemove: () => setState(() => _useFiles = false),
                      ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (voice.isListening)
                  _CircleAction(
                    tooltip: 'Cancel',
                    background: colors.surfaceContainerLowest,
                    foreground: colors.onSurfaceVariant,
                    icon: Symbols.close_rounded,
                    onPressed: voiceController.cancel,
                  )
                else
                  MenuAnchor(
                    alignmentOffset: const Offset(0, AppSpacing.sm),
                    menuChildren: [
                      MenuItemButton(
                        leadingIcon: const _MenuIcon(
                          Symbols.description_rounded,
                        ),
                        onPressed: () => unawaited(_attach()),
                        child: const Text('Attach a text file'),
                      ),
                      MenuItemButton(
                        leadingIcon: const _MenuIcon(
                          Symbols.folder_open_rounded,
                        ),
                        onPressed: () => setState(() => _useFiles = true),
                        child: const Text('Use workspace files'),
                      ),
                    ],
                    builder: (_, menu, _) => _CircleAction(
                      tooltip: 'Add to message',
                      background: colors.primary.withValues(alpha: 0.1),
                      foreground: state.isBusy
                          ? colors.onSurfaceVariant.withValues(alpha: 0.4)
                          : colors.primary,
                      icon: Symbols.add_rounded,
                      onPressed: state.isBusy
                          ? null
                          : () => menu.isOpen ? menu.close() : menu.open(),
                    ),
                  ),
                Expanded(
                  child: TextField(
                    controller: _textController,
                    focusNode: _focusNode,
                    readOnly: voice.isListening,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) {
                      voiceController.clearProblem();
                      if (_attachmentProblem != null) {
                        setState(() => _attachmentProblem = null);
                      }
                    },
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: voice.isListening
                          ? null
                          : _useFiles
                          ? 'Message about your files'
                          : _attachment != null
                          ? 'Message about this file'
                          : 'Message',
                      hint: voice.isListening
                          ? GlintText(
                              'Listening…',
                              style: theme.textTheme.bodyLarge,
                            )
                          : null,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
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
                  child: ValueListenableBuilder(
                    // The switcher only sees the outer key.
                    key: ValueKey((state.isBusy, voice.isListening)),
                    valueListenable: _textController,
                    builder: (_, value, _) => _mainAction(
                      colors,
                      isBusy: state.isBusy,
                      isListening: voice.isListening,
                      offersVoice: canSpeak && value.text.trim().isEmpty,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _mainAction(
    ColorScheme colors, {
    required bool isBusy,
    required bool isListening,
    required bool offersVoice,
  }) {
    if (isBusy) {
      return _CircleAction(
        tooltip: 'Stop',
        background: colors.surfaceContainerLowest,
        foreground: colors.error,
        icon: Symbols.stop_rounded,
        onPressed: _stop,
      );
    }
    final (tooltip, icon, onPressed) = isListening
        ? (
            'Finish speaking',
            Symbols.check_rounded,
            ref.read(voiceInputControllerProvider.notifier).finish,
          )
        : offersVoice
        ? ('Speak a message', Symbols.mic_rounded, _listen)
        : ('Send', Symbols.arrow_upward_rounded, _send);
    return _CircleAction(
      tooltip: tooltip,
      background: colors.primary,
      foreground: colors.onPrimary,
      icon: icon,
      onPressed: onPressed,
    );
  }
}

class _MenuIcon extends StatelessWidget {
  const _MenuIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => AppRoundedIcon(
    icon,
    filled: true,
    size: AppSizes.iconMd,
    color: Theme.of(context).colorScheme.primary,
  );
}

/// Something that goes with the next message, and can be taken away again.
class _MessageExtra extends StatelessWidget {
  const _MessageExtra({
    required this.icon,
    required this.label,
    required this.onRemove,
  });

  final IconData icon;
  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => InputChip(
    avatar: Icon(icon, size: AppSizes.iconSm),
    label: Text(label, overflow: TextOverflow.ellipsis),
    deleteIcon: const Icon(Symbols.close_rounded, size: AppSizes.iconSm),
    deleteButtonTooltipMessage: 'Remove',
    onDeleted: onRemove,
  );
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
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
  final VoidCallback? onPressed;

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
            width: 48,
            height: 48,
            child: Icon(icon, size: AppSizes.iconMd, color: foreground),
          ),
        ),
      ),
    );
  }
}
