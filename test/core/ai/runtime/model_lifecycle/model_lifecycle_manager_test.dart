import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/inference_coordinator.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_download_service.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_integrity_verifier.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_manager.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';

class _FakeDownloadService implements ModelDownloadService {
  _FakeDownloadService(this.location, {ModelDownloadSnapshot? startResult})
    : startResult =
          startResult ?? const ModelDownloadSnapshot(status: 'queued');

  final ModelDownloadLocation location;
  final ModelDownloadSnapshot startResult;
  Future<void> Function()? beforeStart;
  ModelDownloadSnapshot? initialSnapshot;
  final StreamController<ModelDownloadSnapshot> events =
      StreamController<ModelDownloadSnapshot>.broadcast(sync: true);
  int startCount = 0;
  int watchCount = 0;

  @override
  Future<ModelDownloadLocation> getLocation() async => location;

  @override
  Stream<ModelDownloadSnapshot> watch() async* {
    watchCount++;
    final persisted = initialSnapshot;
    if (persisted != null) yield persisted;
    yield* events.stream;
  }

  @override
  Future<ModelDownloadSnapshot> start() async {
    startCount++;
    await beforeStart?.call();
    return startResult;
  }
}

class _FakeInferenceEngine implements InferenceEngine {
  bool failLoad = false;
  Completer<void>? loadCompleter;
  int generateCount = 0;
  final List<String> loadedPaths = [];

  @override
  Future<void> loadModel(String modelPath) async {
    await loadCompleter?.future;
    if (failLoad) {
      throw const InferenceEngineException(
        code: 'LOAD_FAILED',
        message: 'internal',
      );
    }
    loadedPaths.add(modelPath);
  }

  @override
  Stream<String> generate(String prompt) async* {
    generateCount++;
    yield 'ok';
  }

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _ControlledIntegrityVerifier extends ModelIntegrityVerifier {
  _ControlledIntegrityVerifier({this._verify})
    : super(expectedSizeBytes: 1, expectedSha256: 'unused-in-test');

  final Future<bool> Function()? _verify;
  int verifyCount = 0;

  @override
  Future<bool> verify(String path) {
    verifyCount++;
    return _verify?.call() ?? Future<bool>.value(true);
  }
}

void main() {
  late Directory directory;
  late File modelFile;
  late File temporaryFile;
  late List<int> artifactBytes;
  late ModelIntegrityVerifier verifier;
  late _FakeDownloadService downloads;
  late _FakeInferenceEngine engine;
  late InferenceCoordinator coordinator;
  late ModelLifecycleManager manager;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('model-lifecycle-');
    modelFile = File('${directory.path}/model.litertlm');
    temporaryFile = File('${directory.path}/model.litertlm.part');
    artifactBytes = [1, 4, 9, 16, 25];
    verifier = ModelIntegrityVerifier(
      expectedSizeBytes: artifactBytes.length,
      expectedSha256: sha256.convert(artifactBytes).toString(),
    );
    downloads = _FakeDownloadService(
      ModelDownloadLocation(
        modelPath: modelFile.path,
        temporaryPath: temporaryFile.path,
        availableBytes: 1000,
      ),
    );
    engine = _FakeInferenceEngine();
    coordinator = InferenceCoordinator(engine);
    manager = ModelLifecycleManager(
      downloadService: downloads,
      inferenceCoordinator: coordinator,
      integrityVerifier: verifier,
    );
  });

  tearDown(() async {
    await manager.dispose();
    await coordinator.dispose();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test(
    'automatically starts one download when no model is installed',
    () async {
      await manager.initialize();
      await manager.initialize();

      expect(downloads.startCount, 1);
      expect(manager.state.phase, ModelLifecyclePhase.downloading);
    },
  );

  test(
    'verifies, atomically installs, and loads a completed download',
    () async {
      await manager.initialize();
      await temporaryFile.writeAsBytes(artifactBytes);

      downloads.events.add(
        const ModelDownloadSnapshot(
          status: 'succeeded',
          downloadedBytes: 5,
          totalBytes: 5,
        ),
      );
      await _waitFor(() => manager.state.phase == ModelLifecyclePhase.ready);

      expect(await modelFile.readAsBytes(), artifactBytes);
      expect(await temporaryFile.exists(), isFalse);
      expect(coordinator.isModelLoaded, isTrue);
      expect(engine.loadedPaths, [modelFile.path]);
    },
  );

  test('publishes persisted download progress and connection state', () async {
    await manager.initialize();

    downloads.events.add(
      const ModelDownloadSnapshot(
        status: 'running',
        downloadedBytes: 512,
        totalBytes: 1024,
      ),
    );
    expect(manager.state.phase, ModelLifecyclePhase.downloading);
    expect(manager.state.downloadedBytes, 512);
    expect(manager.state.totalBytes, 1024);

    downloads.events.add(
      const ModelDownloadSnapshot(
        status: 'waitingForConnection',
        downloadedBytes: 512,
        totalBytes: 1024,
      ),
    );
    expect(manager.state.downloadStatus, 'waitingForConnection');
  });

  test('recovers a completed download reported by persisted work', () async {
    downloads = _FakeDownloadService(
      downloads.location,
      startResult: const ModelDownloadSnapshot(status: 'succeeded'),
    );
    manager = ModelLifecycleManager(
      downloadService: downloads,
      inferenceCoordinator: coordinator,
      integrityVerifier: verifier,
    );
    await temporaryFile.writeAsBytes(artifactBytes);

    await manager.initialize();

    expect(manager.state.phase, ModelLifecyclePhase.ready);
    expect(await modelFile.readAsBytes(), artifactBytes);
    expect(coordinator.isModelLoaded, isTrue);
  });

  test(
    'does not treat a prior WorkManager success as a new temp download',
    () async {
      await modelFile.writeAsBytes(artifactBytes);
      downloads.initialSnapshot = const ModelDownloadSnapshot(
        status: 'succeeded',
        downloadedBytes: 5,
        totalBytes: 5,
      );

      await manager.initialize();

      expect(manager.state.phase, ModelLifecyclePhase.ready);
      expect(downloads.watchCount, 0);
      expect(downloads.startCount, 0);
      expect(coordinator.isModelLoaded, isTrue);
    },
  );

  test('loads a model that appears while download startup is racing', () async {
    downloads = _FakeDownloadService(
      downloads.location,
      startResult: const ModelDownloadSnapshot(status: 'installed'),
    )..beforeStart = () => modelFile.writeAsBytes(artifactBytes);
    manager = ModelLifecycleManager(
      downloadService: downloads,
      inferenceCoordinator: coordinator,
      integrityVerifier: verifier,
    );

    await manager.initialize();

    expect(downloads.startCount, 1);
    expect(manager.state.phase, ModelLifecyclePhase.ready);
    expect(coordinator.isModelLoaded, isTrue);
  });

  test(
    'preserves a valid installed model and does not download again',
    () async {
      await modelFile.writeAsBytes(artifactBytes);
      await temporaryFile.writeAsBytes([1, 2]);

      await manager.initialize();

      expect(await modelFile.readAsBytes(), artifactBytes);
      expect(await temporaryFile.readAsBytes(), [1, 2]);
      expect(downloads.startCount, 0);
    },
  );

  test(
    'rejects an interrupted temporary file before requesting a fresh download',
    () async {
      await manager.initialize();
      await temporaryFile.writeAsBytes(artifactBytes.take(2).toList());
      downloads.events.add(
        const ModelDownloadSnapshot(
          status: 'succeeded',
          downloadedBytes: 2,
          totalBytes: 5,
        ),
      );
      await _waitFor(() => downloads.startCount == 2);

      expect(await modelFile.exists(), isFalse);
      expect(await temporaryFile.exists(), isFalse);
      expect(coordinator.isModelLoaded, isFalse);
    },
  );

  test('skips download and silently loads a valid installed model', () async {
    await modelFile.writeAsBytes(artifactBytes);

    await manager.initialize();

    expect(downloads.startCount, 0);
    expect(manager.state.phase, ModelLifecyclePhase.ready);
    expect(coordinator.isModelLoaded, isTrue);
  });

  test('maps an installed-file read error to verification failure', () async {
    await modelFile.writeAsBytes(artifactBytes);
    final readFailureVerifier = _ControlledIntegrityVerifier(
      verify: () =>
          Future<bool>.error(const FileSystemException('model read failed')),
    );
    manager = ModelLifecycleManager(
      downloadService: downloads,
      inferenceCoordinator: coordinator,
      integrityVerifier: readFailureVerifier,
    );

    await manager.initialize();

    expect(manager.state.phase, ModelLifecyclePhase.verificationFailed);
    expect(await modelFile.exists(), isTrue);
    expect(downloads.startCount, 0);
  });

  test(
    'does not verify twice when download events race the start result',
    () async {
      final verificationResult = Completer<bool>();
      final countingVerifier = _ControlledIntegrityVerifier(
        verify: () => verificationResult.future,
      );
      downloads = _FakeDownloadService(
        downloads.location,
        startResult: const ModelDownloadSnapshot(status: 'succeeded'),
      );
      downloads.beforeStart = () async {
        await temporaryFile.writeAsBytes(artifactBytes);
        downloads.events.add(const ModelDownloadSnapshot(status: 'succeeded'));
      };
      manager = ModelLifecycleManager(
        downloadService: downloads,
        inferenceCoordinator: coordinator,
        integrityVerifier: countingVerifier,
      );

      await manager.initialize();
      expect(countingVerifier.verifyCount, 1);
      verificationResult.complete(true);
      await _waitFor(() => manager.state.phase == ModelLifecyclePhase.ready);

      expect(countingVerifier.verifyCount, 1);
      expect(await modelFile.exists(), isTrue);
    },
  );

  test(
    'disposal prevents an in-flight verification from loading the model',
    () async {
      await modelFile.writeAsBytes(artifactBytes);
      final verificationResult = Completer<bool>();
      final controlledVerifier = _ControlledIntegrityVerifier(
        verify: () => verificationResult.future,
      );
      manager = ModelLifecycleManager(
        downloadService: downloads,
        inferenceCoordinator: coordinator,
        integrityVerifier: controlledVerifier,
      );

      final initialization = manager.initialize();
      await _waitFor(() => controlledVerifier.verifyCount == 1);
      await manager.dispose();
      verificationResult.complete(true);
      await initialization;

      expect(engine.loadedPaths, isEmpty);
      expect(coordinator.isModelLoaded, isFalse);
    },
  );

  test(
    'keeps a later-launch app visible while the installed model loads',
    () async {
      await modelFile.writeAsBytes(artifactBytes);
      engine.loadCompleter = Completer<void>();

      final initialization = manager.initialize();
      await _waitFor(() => manager.state.phase == ModelLifecyclePhase.loading);

      expect(manager.state.keepAppVisible, isTrue);
      expect(downloads.startCount, 0);
      engine.loadCompleter!.complete();
      await initialization;
      expect(manager.state.phase, ModelLifecyclePhase.ready);
    },
  );

  test(
    'keeps the installation screen through first-install model loading',
    () async {
      engine.loadCompleter = Completer<void>();
      await manager.initialize();
      await temporaryFile.writeAsBytes(artifactBytes);
      downloads.events.add(
        const ModelDownloadSnapshot(
          status: 'succeeded',
          downloadedBytes: 5,
          totalBytes: 5,
        ),
      );
      await _waitFor(() => manager.state.phase == ModelLifecyclePhase.loading);

      expect(manager.state.keepAppVisible, isFalse);
      engine.loadCompleter!.complete();
      await _waitFor(() => manager.state.phase == ModelLifecyclePhase.ready);
    },
  );

  test('repairs a checksum mismatch with one fresh download', () async {
    await manager.initialize();
    await temporaryFile.writeAsBytes([5, 4, 3, 2, 1]);
    downloads.events.add(
      const ModelDownloadSnapshot(
        status: 'succeeded',
        downloadedBytes: 5,
        totalBytes: 5,
      ),
    );
    await _waitFor(() => downloads.startCount == 2);

    await temporaryFile.writeAsBytes(artifactBytes);
    downloads.events.add(
      const ModelDownloadSnapshot(
        status: 'succeeded',
        downloadedBytes: 5,
        totalBytes: 5,
      ),
    );
    await _waitFor(() => manager.state.phase == ModelLifecyclePhase.ready);

    expect(await modelFile.readAsBytes(), artifactBytes);
    expect(downloads.startCount, 2);
    expect(coordinator.isModelLoaded, isTrue);
  });

  test('stops automatic repair after a second checksum mismatch', () async {
    await manager.initialize();
    await temporaryFile.writeAsBytes([5, 4, 3, 2, 1]);
    downloads.events.add(
      const ModelDownloadSnapshot(
        status: 'succeeded',
        downloadedBytes: 5,
        totalBytes: 5,
      ),
    );
    await _waitFor(() => downloads.startCount == 2);

    await temporaryFile.writeAsBytes([5, 4, 3, 2, 1]);
    downloads.events.add(
      const ModelDownloadSnapshot(
        status: 'succeeded',
        downloadedBytes: 5,
        totalBytes: 5,
      ),
    );
    await _waitFor(
      () => manager.state.phase == ModelLifecyclePhase.verificationFailed,
    );

    expect(await modelFile.exists(), isFalse);
    expect(coordinator.isModelLoaded, isFalse);
  });

  test(
    'reports insufficient storage without requesting a second transfer',
    () async {
      downloads = _FakeDownloadService(
        downloads.location,
        startResult: const ModelDownloadSnapshot(status: 'insufficientStorage'),
      );
      manager = ModelLifecycleManager(
        downloadService: downloads,
        inferenceCoordinator: coordinator,
        integrityVerifier: verifier,
      );

      await manager.initialize();

      expect(manager.state.phase, ModelLifecyclePhase.insufficientStorage);
      expect(downloads.startCount, 1);
    },
  );

  test(
    'retry after a load failure loads the verified installed model again',
    () async {
      await modelFile.writeAsBytes(artifactBytes);
      engine.failLoad = true;
      await manager.initialize();

      expect(manager.state.phase, ModelLifecyclePhase.loadingFailed);
      engine.failLoad = false;
      await manager.retry();

      expect(manager.state.phase, ModelLifecyclePhase.ready);
      expect(downloads.startCount, 0);
    },
  );
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue);
}
