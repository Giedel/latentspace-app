import 'package:flutter/services.dart';

/// Why speech did not work.
enum SpeechProblem {
  permissionDenied,
  nothingHeard,
  languageMissing,

  /// Android can download the language, see [SpeechService.downloadLanguage].
  languageDownloadable,
  unavailable,
  failed,

  /// Stopped by the user or by leaving the app. Needs no message.
  cancelled,
}

class SpeechException implements Exception {
  const SpeechException(this.problem);

  final SpeechProblem problem;

  @override
  String toString() => 'SpeechException: ${problem.name}';
}

/// Turns speech into text, on the device only.
abstract interface class SpeechService {
  /// Whether the device recognizes speech without sending audio anywhere.
  Future<bool> canListen();

  /// Lets Android download what [listen] needs. Android shows the progress.
  Future<void> downloadLanguage();

  /// Listens until the user stops talking and returns the words.
  ///
  /// [onHeard] gets the words so far, which can still change. Asks for the
  /// microphone permission if needed. Throws a [SpeechException].
  Future<String> listen({required void Function(String text) onHeard});

  /// Ends listening early. [listen] then returns what was heard.
  Future<void> finishListening();

  /// Ends listening and discards what was heard.
  Future<void> cancelListening();
}

/// Uses the speech recognition of Android. Other platforms report that they
/// cannot listen.
class PlatformSpeechService implements SpeechService {
  PlatformSpeechService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'heard') _onHeard?.call(call.arguments as String);
    });
  }

  static const _channel = MethodChannel('com.latentspace/speech');

  void Function(String text)? _onHeard;

  @override
  Future<bool> canListen() => _can('canListen');

  @override
  Future<void> downloadLanguage() => _call<void>('downloadLanguage');

  @override
  Future<String> listen({required void Function(String text) onHeard}) async {
    _onHeard = onHeard;
    try {
      return await _call<String>('listen') ?? '';
    } finally {
      // A newer request may have replaced this one.
      if (identical(_onHeard, onHeard)) _onHeard = null;
    }
  }

  @override
  Future<void> finishListening() => _call<void>('finishListening');

  @override
  Future<void> cancelListening() => _call<void>('cancelListening');

  Future<bool> _can(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const SpeechException(SpeechProblem.unavailable);
    } on PlatformException catch (error) {
      throw SpeechException(switch (error.code) {
        'PERMISSION' => SpeechProblem.permissionDenied,
        'NOTHING_HEARD' => SpeechProblem.nothingHeard,
        'LANGUAGE' => SpeechProblem.languageMissing,
        'LANGUAGE_DOWNLOAD' => SpeechProblem.languageDownloadable,
        'UNAVAILABLE' => SpeechProblem.unavailable,
        'CANCELLED' => SpeechProblem.cancelled,
        _ => SpeechProblem.failed,
      });
    }
  }
}
