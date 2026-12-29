import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/service_providers.dart';
import '../../../core/speech/speech_service.dart';
import 'chat_controller.dart';

/// Whether answers can be read aloud on this device.
final canReadAloudProvider = FutureProvider<bool>(
  (ref) => ref.watch(speechServiceProvider).canSpeak(),
);

/// The message being read, and the last one that could not be read.
typedef ReadAloudState = ({String? readingId, String? failedId});

/// Reads one answer at a time. A new request or another chat stops it.
class ReadAloudController extends Notifier<ReadAloudState> {
  static const _idle = (readingId: null, failedId: null);

  SpeechService get _speech => ref.read(speechServiceProvider);

  @override
  ReadAloudState build() {
    final speech = ref.watch(speechServiceProvider);
    ref.listen(
      chatControllerProvider.select(
        (chat) => (chat.isBusy, chat.conversationId),
      ),
      (_, _) => stop(),
    );
    ref.onDispose(() => speech.stopSpeaking().ignore());
    return _idle;
  }

  /// Starts reading, or stops when [messageId] is being read already.
  Future<void> toggle(String messageId, String text) async {
    if (state.readingId == messageId) return stop();
    state = (readingId: messageId, failedId: null);
    var hasFailed = false;
    try {
      await _speech.speak(plainForSpeech(text));
    } on SpeechException catch (error) {
      debugPrint('Reading aloud failed: $error');
      hasFailed = error.problem != SpeechProblem.cancelled;
    }
    // Something else may have started or stopped it in the meantime.
    if (!ref.mounted || state.readingId != messageId) return;
    state = (readingId: null, failedId: hasFailed ? messageId : null);
  }

  Future<void> stop() async {
    if (state.readingId == null) return;
    state = _idle;
    try {
      await _speech.stopSpeaking();
    } on SpeechException catch (error) {
      debugPrint('Reading aloud could not be stopped: $error');
    }
  }
}

final readAloudControllerProvider =
    NotifierProvider<ReadAloudController, ReadAloudState>(
      ReadAloudController.new,
    );

/// Removes the Markdown signs that a voice would read out.
String plainForSpeech(String text) => text
    .replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]*\)'),
      (match) => match.group(1)!,
    )
    .replaceAll(
      RegExp(r'^[ \t]*(?:(?:#{1,6}|[-*•>])[ \t]+|```\w*)', multiLine: true),
      '',
    )
    .replaceAll(RegExp(r'\*\*|__|`'), '')
    .trim();
