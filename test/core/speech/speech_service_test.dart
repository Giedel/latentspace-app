import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/speech/speech_service.dart';
import 'package:latentspace/core/speech/voice_pack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.latentspace/speech');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Future<Object?>? Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  test('a platform without speech reports that it has none', () async {
    final speech = PlatformSpeechService();

    expect(await speech.canListen(), isFalse);
    expect(await speech.canSpeak(), isFalse);
    await expectLater(
      speech.listen(onHeard: (_) {}),
      throwsA(
        isA<SpeechException>().having(
          (error) => error.problem,
          'problem',
          SpeechProblem.unavailable,
        ),
      ),
    );
  });

  test(
    'a conversation passes on every utterance and ends with a reason',
    () async {
      final calls = <String>[];
      answer((call) async {
        calls.add(call.method);
        return call.method == 'startConversation' ? true : null;
      });
      Future<void> native(String method, Object? arguments) =>
          messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, arguments)),
            (_) {},
          );
      final events = <Object>[];
      PlatformSpeechService()
          .converse(onInterruptible: events.add)
          .listen(events.add, onError: events.add);
      await pumpEventQueue();
      await native('conversationHeard', {'text': 'Hi', 'isFinal': false});
      await native('conversationHeard', {'text': 'Hi there', 'isFinal': true});
      await native('conversationInterruptible', false);
      await native('conversationEnded', 'LANGUAGE');
      await pumpEventQueue();

      expect(events.take(4), [
        true,
        (text: 'Hi', isFinal: false),
        (text: 'Hi there', isFinal: true),
        false,
      ]);
      expect(
        events.last,
        isA<SpeechException>().having(
          (error) => error.problem,
          'problem',
          SpeechProblem.languageMissing,
        ),
      );
      expect(calls, ['startConversation']);
    },
  );

  test('leaving a conversation switches the microphone off', () async {
    final calls = <String>[];
    answer((call) async {
      calls.add(call.method);
      return null;
    });
    final hearing = PlatformSpeechService()
        .converse(onInterruptible: (_) {})
        .listen((_) {});
    await pumpEventQueue();
    await hearing.cancel();
    expect(calls, ['startConversation', 'stopConversation']);
  });

  test('passes on the words heard so far, then the result', () async {
    answer((call) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('heard', 'Buy')),
        (_) {},
      );
      return 'Buy milk';
    });
    final heard = <String>[];

    final text = await PlatformSpeechService().listen(onHeard: heard.add);

    expect(text, 'Buy milk');
    expect(heard, ['Buy']);
  });

  group('with a chosen voice', () {
    final pack = voicePacks.first;
    final choice = (pack: pack, voice: pack.voices.last);

    test('names it for each text', () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return null;
      });
      await PlatformSpeechService(chosenVoice: () async => choice)
          .speak('Hello');
      expect(calls.single.arguments, {
        'text': 'Hello',
        'voiceFile': pack.file,
        'voiceId': pack.voices.last.id,
      });
    });

    test('says when a slow voice is wanted anyway', () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return null;
      });
      await PlatformSpeechService(
        chosenVoice: () async => choice,
        usesSlowVoice: () async => true,
      ).speak('Hello');
      expect(calls.single.arguments, containsPair('evenIfSlow', true));
    });

    test('reports whether the voice keeps up', () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return false;
      });
      expect(await PlatformSpeechService().keepsUp(choice), isFalse);
      expect(calls.single.method, 'keepsUp');
      expect(calls.single.arguments, {
        'voiceFile': pack.file,
        'voiceId': pack.voices.last.id,
      });

      answer((_) => throw PlatformException(code: 'FAILED'));
      await expectLater(
        PlatformSpeechService().keepsUp(choice),
        throwsA(isA<SpeechException>()),
      );
    });

    test('stays silent when stopped before the voice is known', () async {
      final calls = <String>[];
      answer((call) async {
        calls.add(call.method);
        return null;
      });
      final known = Completer<VoiceChoice?>();
      final service = PlatformSpeechService(chosenVoice: () => known.future);
      final speaking = service.speak('Hello');
      await service.stopSpeaking();
      known.complete(choice);
      await speaking;
      expect(calls, ['stopSpeaking']);
    });

    test("uses Android's voice when the setting cannot be read", () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return null;
      });
      await PlatformSpeechService(chosenVoice: () => throw StateError('closed'))
          .speak('Hello');
      expect(calls.single.arguments, {'text': 'Hello'});
    });
  });

  for (final (code, problem) in [
    ('PERMISSION', SpeechProblem.permissionDenied),
    ('NOTHING_HEARD', SpeechProblem.nothingHeard),
    ('LANGUAGE', SpeechProblem.languageMissing),
    ('LANGUAGE_DOWNLOAD', SpeechProblem.languageDownloadable),
    ('UNAVAILABLE', SpeechProblem.unavailable),
    ('CANCELLED', SpeechProblem.cancelled),
    ('FAILED', SpeechProblem.failed),
  ]) {
    test('$code becomes ${problem.name}', () async {
      answer((_) => throw PlatformException(code: code));

      await expectLater(
        PlatformSpeechService().listen(onHeard: (_) {}),
        throwsA(
          isA<SpeechException>().having(
            (error) => error.problem,
            'problem',
            problem,
          ),
        ),
      );
    });
  }
}
