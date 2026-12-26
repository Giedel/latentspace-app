import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_catalog.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_descriptor.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_file_manager.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_controller.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_state.dart';
import 'package:latentspace/core/database/app_database.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/services/service_providers.dart';

import '../../../helpers/test_database.dart';

class _TestInferenceEngine implements InferenceEngine {
  final List<String> loadedPaths = [];
  final Completer<void> loadStarted = Completer<void>();
  Completer<void>? loadGate;
  int failuresRemaining = 0;

  @override
  Future<void> loadModel(String modelPath) async {
    loadedPaths.add(modelPath);
    if (!loadStarted.isCompleted) loadStarted.complete();
    await loadGate?.future;
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw StateError('native failure with private path');
    }
  }

  @override
  Stream<String> generate(String prompt) => const Stream.empty();

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _TestModelFileManager extends ModelFileManager {
  _TestModelFileManager(this.modelPath, this.profile, this.directoryPath);

  final String modelPath;
  ModelDeviceProfile profile;
  final String directoryPath;

  @override
  Future<ModelDeviceProfile> getDeviceProfile() async => profile;

  @override
  Future<List<ModelDescriptor>> listImportedModels() async => [
    ModelDescriptor(
      id: modelPath,
      displayName: ModelCatalog.models.single.artifactUri.pathSegments.last,
      modelPath: modelPath,
    ),
  ];

  @override
  Future<String> getModelDirectoryPath() async => directoryPath;
}

void main() {
  late AppDatabase database;
  late ProviderContainer container;
  late Directory directory;
  late String modelPath;
  late _TestInferenceEngine engine;
  late _TestModelFileManager fileManager;
  final model = ModelCatalog.models.single;

  setUp(() async {
    database = createTestDatabase();
    directory = await Directory.systemTemp.createTemp('model-runtime-test');
    modelPath = '${directory.path}/${model.artifactUri.pathSegments.last}';
    engine = _TestInferenceEngine();
    fileManager = _TestModelFileManager(
      modelPath,
      ModelDeviceProfile(
        androidApiLevel: 33,
        totalPhysicalMemoryBytes: 8000000000,
        availablePhysicalMemoryBytes: model.estimatedPeakMemoryBytes + 1,
        isLowRamDevice: false,
      ),
      directory.path,
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        inferenceEngineProvider.overrideWithValue(engine),
        modelFileManagerProvider.overrideWithValue(fileManager),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> createValidSizedModelFile() async {
    final file = File(modelPath);
    await file.create(recursive: true);
    final handle = await file.open(mode: FileMode.write);
    await handle.truncate(model.fileSizeBytes);
    await handle.close();
  }

  Future<void> selectModel() async {
    await container
        .read(settingsRepositoryProvider)
        .setSelectedModelId(model.id);
  }

  test('reports setup needed when no model has been selected', () async {
    await container.read(modelRuntimeControllerProvider.notifier).initialize();

    expect(
      container.read(modelRuntimeControllerProvider).status,
      ModelRuntimeStatus.needsSetup,
    );
    expect(engine.loadedPaths, isEmpty);
  });

  test('fails clearly when the selected model file is missing', () async {
    await selectModel();

    await container.read(modelRuntimeControllerProvider.notifier).initialize();

    final state = container.read(modelRuntimeControllerProvider);
    expect(state.status, ModelRuntimeStatus.failed);
    expect(state.errorMessage, contains('missing'));
    expect(engine.loadedPaths, isEmpty);
  });

  test('refuses a model file with the wrong size', () async {
    await selectModel();
    await File(modelPath).writeAsString('not a model');

    await container.read(modelRuntimeControllerProvider.notifier).initialize();

    expect(
      container.read(modelRuntimeControllerProvider).status,
      ModelRuntimeStatus.failed,
    );
    expect(engine.loadedPaths, isEmpty);
  });

  test(
    'refuses startup on a device below the model Android API floor',
    () async {
      await selectModel();
      await createValidSizedModelFile();
      fileManager.profile = const ModelDeviceProfile(
        androidApiLevel: 23,
        totalPhysicalMemoryBytes: 8000000000,
        availablePhysicalMemoryBytes: 4000000000,
        isLowRamDevice: false,
      );

      await container
          .read(modelRuntimeControllerProvider.notifier)
          .initialize();

      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.failed,
      );
      expect(engine.loadedPaths, isEmpty);
    },
  );

  test(
    'refuses startup when available physical memory is insufficient',
    () async {
      await selectModel();
      await createValidSizedModelFile();
      fileManager.profile = ModelDeviceProfile(
        androidApiLevel: 33,
        totalPhysicalMemoryBytes: 8000000000,
        availablePhysicalMemoryBytes: model.estimatedPeakMemoryBytes - 1,
        isLowRamDevice: false,
      );

      await container
          .read(modelRuntimeControllerProvider.notifier)
          .initialize();

      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.failed,
      );
      expect(engine.loadedPaths, isEmpty);
    },
  );

  test(
    'does not report ready until the shared engine finishes loading',
    () async {
      await selectModel();
      await createValidSizedModelFile();
      engine.loadGate = Completer<void>();

      final first = container
          .read(modelRuntimeControllerProvider.notifier)
          .initialize();
      final second = container
          .read(modelRuntimeControllerProvider.notifier)
          .initialize();
      await engine.loadStarted.future;

      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.loading,
      );
      expect(engine.loadedPaths, [modelPath]);

      engine.loadGate!.complete();
      await Future.wait([first, second]);

      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.ready,
      );
      await container
          .read(modelRuntimeControllerProvider.notifier)
          .initialize();
      expect(engine.loadedPaths, [modelPath]);
    },
  );

  test(
    'keeps startup failures private and retry can load successfully',
    () async {
      await selectModel();
      await createValidSizedModelFile();
      engine.failuresRemaining = 1;
      final controller = container.read(
        modelRuntimeControllerProvider.notifier,
      );

      await controller.initialize();

      final failed = container.read(modelRuntimeControllerProvider);
      expect(failed.status, ModelRuntimeStatus.failed);
      expect(failed.errorMessage, isNot(contains('private path')));

      await controller.retry();

      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.ready,
      );
      expect(engine.loadedPaths, [modelPath, modelPath]);
    },
  );
}
