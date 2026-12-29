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
