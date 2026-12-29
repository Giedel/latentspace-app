import 'dart:async';

import 'package:latentspace/core/speech/speech_service.dart';

/// Speech whose events a test controls.
class FakeSpeechService implements SpeechService {
  FakeSpeechService({this.listens = true, this.speaks = true});

  final bool listens;
  final bool speaks;

  /// What was read aloud, and 'stop' each time it was stopped.
  final spoken = <String>[];

  /// 'finish' and 'cancel', as requested by the app.
  final ended = <String>[];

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
  Future<void> speak(String text) {
    spoken.add(text);
    return (_speaking = Completer<void>()).future;
  }

  @override
  Future<void> stopSpeaking() async {
    if (_speaking == null) return;
    spoken.add('stop');
    finishSpeaking();
  }
}
