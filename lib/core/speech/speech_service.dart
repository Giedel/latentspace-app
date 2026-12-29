import 'dart:async';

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

/// What was heard in a conversation. The words can still change until
/// [isFinal].
typedef HeardSpeech = ({String text, bool isFinal});

/// Turns speech into text and text into speech, on the device only.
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

  /// Listens until the subscription is cancelled, through many utterances.
  ///
  /// [onInterruptible] tells whether the user is also heard while a text is
  /// being read, and again if that changes. Ends with a [SpeechException].
  Stream<HeardSpeech> converse({
    required void Function(bool isInterruptible) onInterruptible,
  });

  /// Whether the device has a voice that works offline.
  Future<bool> canSpeak();

  /// Returns once the text was read or stopped. Throws a [SpeechException].
  Future<void> speak(String text);

  Future<void> stopSpeaking();
}

/// Uses the speech services of Android. Other platforms report that they
/// cannot listen or speak.
class PlatformSpeechService implements SpeechService {
  PlatformSpeechService() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'heard':
          _onHeard?.call(call.arguments as String);
        case 'conversationHeard':
          final heard = call.arguments as Map;
          _conversation?.add((
            text: heard['text'] as String,
            isFinal: heard['isFinal'] as bool,
          ));
        case 'conversationInterruptible':
          _onInterruptible?.call(call.arguments as bool);
        case 'conversationEnded':
          final conversation = _conversation;
          _conversation = null;
          conversation?.addError(
            SpeechException(_problemOf(call.arguments as String)),
          );
          unawaited(conversation?.close());
      }
    });
  }

  static const _channel = MethodChannel('com.latentspace/speech');

  void Function(String text)? _onHeard;
  void Function(bool isInterruptible)? _onInterruptible;
  StreamController<HeardSpeech>? _conversation;

  @override
  Future<bool> canListen() => _can('canListen');

  @override
  Future<bool> canSpeak() => _can('canSpeak');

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

  @override
  Stream<HeardSpeech> converse({
    required void Function(bool isInterruptible) onInterruptible,
  }) {
    late final StreamController<HeardSpeech> conversation;
    conversation = StreamController(
      onListen: () async {
        _conversation = conversation;
        _onInterruptible = onInterruptible;
        try {
          final isInterruptible = await _call<bool>('startConversation');
          if (identical(_conversation, conversation)) {
            onInterruptible(isInterruptible ?? false);
          }
        } on SpeechException catch (error) {
          if (!identical(_conversation, conversation)) return;
          _conversation = null;
          conversation.addError(error);
          await conversation.close();
        }
      },
      onCancel: () async {
        if (!identical(_conversation, conversation)) return;
        _conversation = null;
        await _call<void>('stopConversation');
      },
    );
    return conversation.stream;
  }

  @override
  Future<void> speak(String text) => _call<void>('speak', {'text': text});

  @override
  Future<void> stopSpeaking() => _call<void>('stopSpeaking');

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
      throw SpeechException(_problemOf(error.code));
    }
  }

  static SpeechProblem _problemOf(String code) => switch (code) {
    'PERMISSION' => SpeechProblem.permissionDenied,
    'NOTHING_HEARD' => SpeechProblem.nothingHeard,
    'LANGUAGE' => SpeechProblem.languageMissing,
    'LANGUAGE_DOWNLOAD' => SpeechProblem.languageDownloadable,
    'UNAVAILABLE' => SpeechProblem.unavailable,
    'CANCELLED' => SpeechProblem.cancelled,
    _ => SpeechProblem.failed,
  };
}
