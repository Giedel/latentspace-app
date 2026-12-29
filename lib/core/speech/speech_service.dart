import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'voice_pack.dart';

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

  /// Also ends [playSample].
  Future<void> stopSpeaking();

  /// Whether a [VoicePack] can run on this device.
  Future<bool> canUseNaturalVoices();

  /// Whether [choice] is fast enough here for a conversation. It is measured
  /// once on each device, which takes a few seconds. Throws a
  /// [SpeechException].
  Future<bool> keepsUp(VoiceChoice choice);

  /// Plays the recording of [voice]. Returns once it ended or was stopped.
  Future<void> playSample(NaturalVoice voice);
}

/// Uses the speech services of Android. Other platforms report that they
/// cannot listen or speak.
class PlatformSpeechService implements SpeechService {
  /// [chosenVoice] is asked before each text. Null means Android's voice, which
  /// is also used while the chosen one is not installed, or is too slow here
  /// unless [usesSlowVoice].
  PlatformSpeechService({this._chosenVoice, this._usesSlowVoice}) {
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

  final Future<VoiceChoice?> Function()? _chosenVoice;
  final Future<bool> Function()? _usesSlowVoice;

  void Function(String text)? _onHeard;
  void Function(bool isInterruptible)? _onInterruptible;
  StreamController<HeardSpeech>? _conversation;

  @override
  Future<bool> canListen() => _can('canListen');

  @override
  Future<bool> canSpeak() async => _can('canSpeak', await _voice());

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
          final isInterruptible = await _call<bool>(
            'startConversation',
            await _voice(),
          );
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
  Future<void> speak(String text) async {
    final request = ++_speakRequest;
    final voice = await _voice();
    // Stopped or replaced while the voice was looked up.
    if (request != _speakRequest) return;
    await _call<void>('speak', {'text': text, ...voice});
  }

  @override
  Future<void> stopSpeaking() {
    _speakRequest++;
    return _call<void>('stopSpeaking');
  }

  @override
  Future<bool> canUseNaturalVoices() => _can('canUseNaturalVoices');

  @override
  Future<bool> keepsUp(VoiceChoice choice) async =>
      await _call<bool>('keepsUp', _argumentsOf(choice)) ??
      (throw const SpeechException(SpeechProblem.failed));

  @override
  Future<void> playSample(NaturalVoice voice) {
    _speakRequest++;
    return _call<void>('playSample', {'asset': voice.sample});
  }

  int _speakRequest = 0;

  static Map<String, Object> _argumentsOf(VoiceChoice choice) => {
    'voiceFile': choice.pack.file,
    'voiceId': choice.voice.id,
  };

  Future<Map<String, Object>> _voice() async {
    try {
      final choice = await _chosenVoice?.call();
      if (choice == null) return const {};
      return {
        ..._argumentsOf(choice),
        if (await _usesSlowVoice?.call() ?? false) 'evenIfSlow': true,
      };
    } catch (error) {
      debugPrint('The chosen voice could not be read: $error');
      return const {};
    }
  }

  Future<bool> _can(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<bool>(method, arguments) ?? false;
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
