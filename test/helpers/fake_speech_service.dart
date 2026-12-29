import 'dart:async';

import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/speech/voice_pack.dart';

/// Speech whose events a test controls.
class FakeSpeechService implements SpeechService {
  FakeSpeechService({this.listens = true, this.speaks = true});

  final bool listens;
  final bool speaks;
  bool hasNaturalVoices = false;

  /// The answer of [keepsUp], or an error when null.
  bool? isFastEnough = true;
  int speedChecks = 0;

  /// What was read aloud, and 'stop' each time it was stopped.
  final spoken = <String>[];

  /// 'finish' and 'cancel', as requested by the app.
  final ended = <String>[];

  /// How often the language was requested, and why that fails, if it does.
  int downloads = 0;
  SpeechProblem? downloadProblem;

  /// Whether a conversation can be interrupted by talking.
  bool isInterruptible = true;

  StreamController<HeardSpeech>? _conversation;

  bool get isConversing => _conversation != null;

  void say(String text, {bool isFinal = true}) =>
      _conversation!.add((text: text, isFinal: isFinal));

  void endConversation(SpeechProblem problem) =>
      _conversation!.addError(SpeechException(problem));

  Completer<String>? _listening;
  Completer<void>? _speaking;
  void Function(String)? _onHeard;

  bool get isListening => _listening != null;

  void hear(String text) => _onHeard!(text);

  void finishWith(String text) => _take()?.complete(text);

  void failWith(SpeechProblem problem) =>
      _take()?.completeError(SpeechException(problem));

  void finishSpeaking([SpeechProblem? problem]) {
    final speaking = _speaking;
    _speaking = null;
    if (problem == null) {
      speaking?.complete();
    } else {
      speaking?.completeError(SpeechException(problem));
    }
  }

  Completer<String>? _take() {
    final listening = _listening;
    _listening = null;
    return listening;
  }

  @override
  Future<bool> canListen() async => listens;

  @override
  Future<bool> canSpeak() async => speaks;

  @override
  Future<void> downloadLanguage() async {
    downloads++;
    if (downloadProblem case final problem?) throw SpeechException(problem);
  }

  @override
  Future<String> listen({required void Function(String text) onHeard}) {
    _onHeard = onHeard;
    return (_listening = Completer<String>()).future;
  }

  @override
  Future<void> finishListening() async => ended.add('finish');

  @override
  Future<void> cancelListening() async {
    ended.add('cancel');
    failWith(SpeechProblem.cancelled);
  }

  @override
  Stream<HeardSpeech> converse({
    required void Function(bool isInterruptible) onInterruptible,
  }) => (_conversation = StreamController<HeardSpeech>(
    onListen: () => onInterruptible(isInterruptible),
    onCancel: () => _conversation = null,
  )).stream;

  @override
  Future<void> speak(String text) {
    spoken.add(text);
    return (_speaking = Completer<void>()).future;
  }

  @override
  Future<bool> canUseNaturalVoices() async => hasNaturalVoices;

  @override
  Future<bool> keepsUp(VoiceChoice choice) async {
    speedChecks++;
    return isFastEnough ?? (throw const SpeechException(SpeechProblem.failed));
  }

  @override
  Future<void> playSample(NaturalVoice voice) => speak(voice.sample);

  @override
  Future<void> stopSpeaking() async {
    if (_speaking == null) return;
    spoken.add('stop');
    finishSpeaking();
  }
}
