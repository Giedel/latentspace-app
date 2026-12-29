import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/speech/speech_service.dart';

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
