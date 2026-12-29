import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/speech/voice_pack.dart';
import 'package:latentspace/core/speech/voice_pack_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const events = EventChannel('com.latentspace/voice_download_progress');
  const methods = MethodChannel('com.latentspace/voice_download');
  final [first, second] = voicePacks;

  tearDown(() {
    messenger.setMockStreamHandler(events, null);
    messenger.setMockMethodCallHandler(methods, null);
  });

  test('waits until every pack is known, then reports each change', () async {
    Object? watched;
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (arguments, sink) {
          watched = arguments;
          sink
            ..success({'file': first.file, 'status': 'installed'})
            ..success({
              'file': second.file,
              'status': 'downloading',
              'downloadedBytes': 5,
            })
            ..success({
              'file': second.file,
              'status': 'failed',
              'error': 'storage',
            })
            ..endOfStream();
        },
      ),
    );

    final states = await PlatformVoicePackService().watch().toList();

    expect(watched, [first.file, second.file]);
    expect(states, hasLength(2));
    expect(states.first[first.file]!.status, VoicePackStatus.installed);
    expect(states.first[second.file]!.downloadedBytes, 5);
    expect(states.last[first.file]!.status, VoicePackStatus.installed);
    expect(states.last[second.file]!.problem, VoicePackProblem.storage);
  });

  test('a download names the file, its fixed address and its check', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return null;
    });
    await PlatformVoicePackService().download(first);
    expect(calls.single.method, 'download');
    expect(calls.single.arguments, {
      'file': first.file,
      'url': first.url,
      'size': first.sizeBytes,
      'sha256': first.sha256,
    });
  });

  test('a failed request is typed', () async {
    messenger.setMockMethodCallHandler(
      methods,
      (_) => throw PlatformException(code: 'FAILED'),
    );
    await expectLater(
      PlatformVoicePackService().remove(first),
      throwsA(isA<VoicePackException>()),
    );
  });

  test('every voice has its own key, recording and address', () {
    final keys = <String>{};
    for (final pack in voicePacks) {
      expect(pack.url, startsWith('https://'));
      expect(pack.url, isNot(contains('/main/')));
      for (final voice in pack.voices) {
        final choice = (pack: pack, voice: voice);
        expect(keys.add(voiceKey(choice)), isTrue);
        expect(voiceForKey(voiceKey(choice)), choice);
        expect(File(voice.sample).existsSync(), isTrue, reason: voice.sample);
      }
    }
    expect(voiceForKey(null), isNull);
    expect(voiceForKey('gone/voice'), isNull);
  });
}
