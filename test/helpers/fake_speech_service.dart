import 'dart:async';

import 'package:latentspace/core/speech/speech_service.dart';

/// Speech whose events a test controls.
class FakeSpeechService implements SpeechService {
  FakeSpeechService({this.listens = true});

  final bool listens;

  /// 'finish' and 'cancel', as requested by the app.
  final ended = <String>[];

  /// How often the language was requested, and why that fails, if it does.
  int downloads = 0;
  SpeechProblem? downloadProblem;

  Completer<String>? _listening;
  void Function(String)? _onHeard;

  bool get isListening => _listening != null;

  void hear(String text) => _onHeard!(text);

  void finishWith(String text) => _take()?.complete(text);

  void failWith(SpeechProblem problem) =>
      _take()?.completeError(SpeechException(problem));

  Completer<String>? _take() {
    final listening = _listening;
    _listening = null;
    return listening;
  }

  @override
  Future<bool> canListen() async => listens;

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
}
