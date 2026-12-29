import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/service_providers.dart';
import '../../../core/speech/speech_service.dart';
import 'read_aloud_controller.dart';

/// Whether a message can be spoken on this device.
final canSpeakMessageProvider = FutureProvider<bool>(
  (ref) => ref.watch(speechServiceProvider).canListen(),
);

@immutable
class VoiceInputState {
  const VoiceInputState({
    this.isListening = false,
    this.heard = '',
    this.problem,
    this.canDownloadLanguage = false,
  });

  final bool isListening;

  /// The words so far, which can still change.
  final String heard;

  /// Why the last attempt gave no words, in plain words for the user.
  final String? problem;

  /// Whether downloading the language solves [problem].
  final bool canDownloadLanguage;
}

/// Listens to one spoken message at a time.
class VoiceInputController extends Notifier<VoiceInputState> {
  SpeechService get _speech => ref.read(speechServiceProvider);

  @override
  VoiceInputState build() {
    final speech = ref.watch(speechServiceProvider);
    ref.onDispose(() {
      speech.cancelListening().ignore();
    });
    return const VoiceInputState();
  }

  /// Returns the spoken words, or null when there are none.
  Future<String?> listen() async {
    if (state.isListening) return null;
    state = const VoiceInputState(isListening: true);
    // Otherwise the microphone hears the answer being read.
    await ref.read(readAloudControllerProvider.notifier).stop();
    try {
      final text = await _speech.listen(
        onHeard: (text) {
          if (!ref.mounted || !state.isListening) return;
          state = VoiceInputState(isListening: true, heard: text);
        },
      );
      if (!ref.mounted) return null;
      state = const VoiceInputState();
      return text.trim().isEmpty ? null : text.trim();
    } on SpeechException catch (error) {
      if (ref.mounted) {
        state = VoiceInputState(
          problem: speechProblemMessage(error.problem),
          canDownloadLanguage:
              error.problem == SpeechProblem.languageDownloadable,
        );
      }
      return null;
    }
  }

  /// Ends early and keeps what was heard.
  Future<void> finish() => _stop(_speech.finishListening);

  /// Ends and discards what was heard.
  Future<void> cancel() => _stop(_speech.cancelListening);

  void clearProblem() {
    if (state.problem != null) state = const VoiceInputState();
  }

  Future<void> _stop(Future<void> Function() stop) async {
    if (!state.isListening) return;
    try {
      await stop();
    } on SpeechException catch (error) {
      debugPrint('Listening could not be stopped: $error');
    }
  }
}

/// What to tell the user. Null when the user stopped it themselves.
String? speechProblemMessage(SpeechProblem problem) => switch (problem) {
  SpeechProblem.cancelled => null,
  SpeechProblem.permissionDenied =>
    'LatentSpace may not use the microphone. You can allow it in the '
        'Android settings of the app.',
  SpeechProblem.nothingHeard => 'Nothing was heard. Please try again.',
  SpeechProblem.languageMissing =>
    'Offline speech recognition for your language is not installed. You '
        'can add it in the Android settings.',
  SpeechProblem.languageDownloadable =>
    'To understand you offline, Android needs to download your language '
        'once.',
  SpeechProblem.unavailable => 'This device cannot recognize speech offline.',
  SpeechProblem.failed => 'That did not work. Please try again.',
};

final voiceInputControllerProvider =
    NotifierProvider<VoiceInputController, VoiceInputState>(
      VoiceInputController.new,
    );
