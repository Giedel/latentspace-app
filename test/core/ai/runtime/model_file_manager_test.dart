import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_file_manager.dart';

const _channel = MethodChannel('com.latentspace/model_import');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
  });

  test(
    'returns an empty list only after a successful empty platform response',
    () async {
      messenger.setMockMethodCallHandler(_channel, (_) async => <dynamic>[]);

      expect(await ModelFileManager().listImportedModels(), isEmpty);
    },
  );

  test(
    'surfaces platform failures instead of reporting no installed models',
    () async {
      messenger.setMockMethodCallHandler(
        _channel,
        (_) async => throw PlatformException(
          code: 'LIST_FAILED',
          message: 'Unable to list models.',
        ),
      );

      await expectLater(
        ModelFileManager().listImportedModels(),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'LIST_FAILED',
          ),
        ),
      );
    },
  );

  test('returns available bytes from the native model-storage query', () async {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'getAvailableStorageBytes');
      return 734003200;
    });

    expect(await ModelFileManager().getAvailableStorageBytes(), 734003200);
  });

  test('returns the shared app-private model directory', () async {
    messenger.setMockMethodCallHandler(
      _channel,
      (call) async {
        expect(call.method, 'getModelDirectoryPath');
        return '/data/user/0/com.latentspace.app/files/models/litert';
      },
    );

    expect(
      await ModelFileManager().getModelDirectoryPath(),
      '/data/user/0/com.latentspace.app/files/models/litert',
    );
  });

  test('parses physical Android memory and low-RAM profile data', () async {
    messenger.setMockMethodCallHandler(
      _channel,
      (call) async {
        expect(call.method, 'getDeviceProfile');
        return {
          'androidApiLevel': 33,
          'totalPhysicalMemoryBytes': 8000000000,
          'availablePhysicalMemoryBytes': 3200000000,
          'isLowRamDevice': false,
        };
      },
    );

    final profile = await ModelFileManager().getDeviceProfile();

    expect(profile.androidApiLevel, 33);
    expect(profile.totalPhysicalMemoryBytes, 8000000000);
    expect(profile.availablePhysicalMemoryBytes, 3200000000);
    expect(profile.isLowRamDevice, isFalse);
  });
}
