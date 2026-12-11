import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/engines/litert/litert_engine.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_descriptor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannelName = 'com.latentspace/inference';
  const eventChannelName = 'com.latentspace/token_stream';
  const standardMethodCodec = StandardMethodCodec();

  late LiteRtEngine engine;
  late List<MethodCall> log;

  setUp(() {
    log = <MethodCall>[];
    engine = LiteRtEngine();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(methodChannelName), (
          MethodCall methodCall,
        ) async {
          log.add(methodCall);
          switch (methodCall.method) {
            case 'loadModel':
              final path = methodCall.arguments['modelPath'] as String?;
              if (path == null || path.contains('non_existent')) {
                throw PlatformException(
                  code: 'FILE_NOT_FOUND',
                  message: 'Model file does not exist',
                );
              }
              return null;

            case 'getDefaultModelDir':
              return '/data/user/0/com.example.latentspace/files/models/litert';

            case 'generate':
              final prompt = methodCall.arguments['prompt'] as String?;
              if (prompt == 'fail_trigger') {
                throw PlatformException(
                  code: 'MODEL_NOT_LOADED',
                  message: 'No model loaded',
                );
              }
              return null;

            case 'cancel':
              return null;

            case 'closeEngine':
              return null;

            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(methodChannelName), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(eventChannelName, null);
  });

  group('LiteRtEngine Platform Channel Tests', () {
    test('loadModel succeeds when valid path is provided', () async {
      await engine.loadModel('models/litert/gemma-4-E2B-it.litertlm');

      expect(log, hasLength(1));
      expect(log.first.method, 'loadModel');
      expect(log.first.arguments, {
        'modelPath': 'models/litert/gemma-4-E2B-it.litertlm',
      });
    });

    test(
      'loadModel throws InferenceEngineException on FILE_NOT_FOUND',
      () async {
        expect(
          () => engine.loadModel('non_existent/model.litertlm'),
          throwsA(
            isA<InferenceEngineException>().having(
              (e) => e.code,
              'code',
              'FILE_NOT_FOUND',
            ),
          ),
        );
      },
    );

    test('getDefaultModelDir returns correct sandbox directory', () async {
      final dir = await engine.getDefaultModelDir();

      expect(dir, '/data/user/0/com.example.latentspace/files/models/litert');
      expect(log.map((call) => call.method), contains('getDefaultModelDir'));
    });

    test('cancel delegates to native method channel', () async {
      await engine.cancel();

      expect(log.map((call) => call.method), contains('cancel'));
    });

    test('dispose delegates to native closeEngine', () async {
      await engine.dispose();

      expect(log.map((call) => call.method), contains('closeEngine'));
    });

    test(
      'generate throws InferenceEngineException when model is not loaded',
      () async {
        expect(
          () => engine.generate('fail_trigger').toList(),
          throwsA(
            isA<InferenceEngineException>().having(
              (e) => e.code,
              'code',
              'MODEL_NOT_LOADED',
            ),
          ),
        );
      },
    );

    test(
      'generate streams tokens and terminates upon receiving endOfStream',
      () async {
        // Mock the EventChannel stream
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler(eventChannelName, (ByteData? message) async {
              final methodCall = standardMethodCodec.decodeMethodCall(message);
              if (methodCall.method == 'listen') {
                // Emit events asynchronously
                Future.microtask(() {
                  void sendEvent(dynamic data) {
                    TestDefaultBinaryMessengerBinding
                        .instance
                        .defaultBinaryMessenger
                        .handlePlatformMessage(
                          eventChannelName,
                          standardMethodCodec.encodeSuccessEnvelope(data),
                          (ByteData? reply) {},
                        );
                  }

                  sendEvent('Hello');
                  sendEvent(' world');
                  sendEvent('!');
                  sendEvent('endOfStream'); // End sentinel
                });

                return standardMethodCodec.encodeSuccessEnvelope(null);
              } else if (methodCall.method == 'cancel') {
                return standardMethodCodec.encodeSuccessEnvelope(null);
              }
              return null;
            });

        final stream = engine.generate('Say hello');
        final tokens = await stream.toList();

        expect(tokens, ['Hello', ' world', '!']);
        expect(tokens, isNot(contains('endOfStream')));
        expect(log.map((call) => call.method), contains('generate'));
      },
    );
  });

  group('ModelDescriptor Data Tests', () {
    test('instantiates with expected properties', () {
      const descriptor = ModelDescriptor(
        id: '/data/user/0/com.example.latentspace/files/models/litert/gemma.litertlm',
        displayName: 'Gemma 4 E2B IT',
        modelPath: '/data/user/0/com.example.latentspace/files/models/litert/gemma.litertlm',
        includesMtpDrafter: true,
      );

      expect(
        descriptor.id,
        '/data/user/0/com.example.latentspace/files/models/litert/gemma.litertlm',
      );
      expect(descriptor.displayName, 'Gemma 4 E2B IT');
      expect(descriptor.includesMtpDrafter, isTrue);
      expect(descriptor.toString(), contains('gemma.litertlm'));
    });

    test('supports value equality based on modelPath', () {
      const modelA = ModelDescriptor(
        id: '/path/model.litertlm',
        displayName: 'model.litertlm',
        modelPath: '/path/model.litertlm',
      );
      const modelB = ModelDescriptor(
        id: '/path/model.litertlm',
        displayName: 'Different Display Name',
        modelPath: '/path/model.litertlm',
      );
      const modelC = ModelDescriptor(
        id: '/path/other.litertlm',
        displayName: 'model.litertlm',
        modelPath: '/path/other.litertlm',
      );

      expect(modelA, equals(modelB));
      expect(modelA.hashCode, equals(modelB.hashCode));
      expect(modelA, isNot(equals(modelC)));
    });
  });
}
