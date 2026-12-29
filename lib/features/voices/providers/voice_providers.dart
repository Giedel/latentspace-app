import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../../../core/services/service_providers.dart';
import '../../../core/speech/speech_service.dart';
import '../../../core/speech/voice_pack.dart';
import '../../../core/speech/voice_pack_service.dart';

/// Whether this device can use the natural voices.
final canUseNaturalVoicesProvider = FutureProvider<bool>(
  (ref) => ref.watch(speechServiceProvider).canUseNaturalVoices(),
);

/// Which packs are on the device, by [VoicePack.file].
final voicePackStatesProvider = StreamProvider<Map<String, VoicePackState>>(
  (ref) => ref.watch(voicePackServiceProvider).watch(),
);

/// The chosen voice. Null means Android's voice.
class AssistantVoiceController extends AsyncNotifier<VoiceChoice?> {
  @override
  Future<VoiceChoice?> build() async => voiceForKey(
    await ref.read(settingsRepositoryProvider).getString(assistantVoiceKey),
  );

  Future<void> choose(VoiceChoice? choice) async {
    final previous = state;
    state = AsyncData(choice);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setString(assistantVoiceKey, choice == null ? '' : voiceKey(choice));
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

final assistantVoiceProvider =
    AsyncNotifierProvider<AssistantVoiceController, VoiceChoice?>(
      AssistantVoiceController.new,
    );

/// The voice that is really used. A pack that is gone is not, whatever the
/// setting says, for example after a restore on another phone.
final activeVoiceProvider = Provider<VoiceChoice?>((ref) {
  final choice = ref.watch(assistantVoiceProvider).value;
  final states = ref.watch(voicePackStatesProvider).value;
  return states?[choice?.pack.file]?.status == VoicePackStatus.installed
      ? choice
      : null;
});

/// Whether the used voice is fast enough for a conversation. Null for Android's
/// voice. Measuring is not repeated by itself after a failure.
final voiceKeepsUpProvider = FutureProvider<bool?>((ref) async {
  final choice = ref.watch(activeVoiceProvider);
  if (choice == null) return null;
  return ref.watch(speechServiceProvider).keepsUp(choice);
}, retry: (_, _) => null);

/// Whether a voice is used although it is slow on this device. Off by default.
class SlowVoiceController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async =>
      await ref.read(settingsRepositoryProvider).getBool(usesSlowVoiceKey) ??
      false;

  Future<void> setEnabled(bool isEnabled) async {
    final previous = state;
    state = AsyncData(isEnabled);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .setBool(usesSlowVoiceKey, isEnabled);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

final slowVoiceControllerProvider =
    AsyncNotifierProvider<SlowVoiceController, bool>(SlowVoiceController.new);

/// Plays one recording at a time. The state is its [NaturalVoice.sample].
class VoiceSampleController extends Notifier<String?> {
  SpeechService get _speech => ref.read(speechServiceProvider);

  @override
  String? build() {
    final speech = ref.watch(speechServiceProvider);
    ref.onDispose(() {
      if (_isPlaying) speech.stopSpeaking().ignore();
    });
    return null;
  }

  bool _isPlaying = false;

  /// Returns false when the recording could not be played.
  Future<bool> toggle(NaturalVoice voice) async {
    if (state == voice.sample) {
      await stop();
      return true;
    }
    state = voice.sample;
    _isPlaying = true;
    var isPlayed = true;
    try {
      await _speech.playSample(voice);
    } on SpeechException catch (error) {
      debugPrint('The recording could not be played: $error');
      isPlayed = error.problem == SpeechProblem.cancelled;
    }
    // Another recording may have replaced it.
    if (ref.mounted && state == voice.sample) {
      state = null;
      _isPlaying = false;
    }
    return isPlayed;
  }

  Future<void> stop() async {
    if (state == null) return;
    state = null;
    _isPlaying = false;
    try {
      await _speech.stopSpeaking();
    } on SpeechException catch (error) {
      debugPrint('The recording could not be stopped: $error');
    }
  }
}

final voiceSampleProvider =
    NotifierProvider.autoDispose<VoiceSampleController, String?>(
      VoiceSampleController.new,
    );
