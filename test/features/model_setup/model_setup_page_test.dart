import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/interfaces/inference_engine.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_catalog.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_download_service.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_file_manager.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_controller.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_runtime_state.dart';
import 'package:latentspace/core/ai/runtime/model_manager/supported_model.dart';
import 'package:latentspace/core/database/database_providers.dart';
import 'package:latentspace/core/database/repositories/settings_repository.dart';
import 'package:latentspace/core/services/service_providers.dart';
import 'package:latentspace/features/model_setup/pages/model_setup_page.dart';
import 'package:material_ui/material_ui.dart';

class _TestInferenceEngine implements InferenceEngine {
  @override
  Future<void> loadModel(String modelPath) async {}

  @override
  Stream<String> generate(String prompt) => const Stream.empty();

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}

class _TestSettingsRepository extends Fake implements SettingsRepository {
  String? selectedModelId;

  @override
  Future<String?> getSelectedModelId() async => selectedModelId;

  @override
  Future<void> setSelectedModelId(String modelId) async {
    selectedModelId = modelId;
  }
}

class _TestModelFileManager extends ModelFileManager {
  _TestModelFileManager(this.directoryPath);

  final String directoryPath;

  @override
  Future<ModelDeviceProfile> getDeviceProfile() async => ModelDeviceProfile(
    androidApiLevel: 33,
    totalPhysicalMemoryBytes: 8000000000,
    availablePhysicalMemoryBytes:
        ModelCatalog.models.single.estimatedPeakMemoryBytes + 1,
    isLowRamDevice: false,
  );

  @override
  Future<String> getModelDirectoryPath() async => directoryPath;
}

class _TestDownloadService extends ModelDownloadService {
  _TestDownloadService() : super(availableStorageBytes: () async => 4000000000);

  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();
  int attempts = 0;
  int failuresRemaining = 0;
  bool cancelled = false;

  @override
  Future<File> download(
    SupportedModel model,
    Directory modelDirectory, {
    required void Function(ModelDownloadProgress) onProgress,
  }) async {
    attempts++;
    onProgress(
      ModelDownloadProgress(
        receivedBytes: model.fileSizeBytes ~/ 2,
        totalBytes: model.fileSizeBytes,
        isTotalKnown: true,
      ),
    );
    if (!started.isCompleted) started.complete();
    if (release.isCompleted == false && failuresRemaining == 0) {
      await release.future;
    }
    if (cancelled) throw const ModelDownloadCancelledException();
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw const ModelDownloadException(
        'There is not enough free storage to download this model.',
      );
    }
    return File(
      '${modelDirectory.path}/${model.artifactUri.pathSegments.last}',
    );
  }

  @override
  void cancelDownload() {
    cancelled = true;
    if (!release.isCompleted) release.complete();
  }
}

Future<ProviderContainer> _pumpSetup(
  WidgetTester tester, {
  required Directory directory,
  required _TestDownloadService downloadService,
  required _TestSettingsRepository settingsRepository,
}) async {
  final container = ProviderContainer(
    overrides: [
      inferenceEngineProvider.overrideWithValue(_TestInferenceEngine()),
      settingsRepositoryProvider.overrideWithValue(settingsRepository),
      modelFileManagerProvider.overrideWithValue(
        _TestModelFileManager(directory.path),
      ),
      modelDownloadServiceProvider.overrideWithValue(downloadService),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ModelSetupPage()),
    ),
  );
  await _pumpUntil(
    tester,
    () =>
        container.read(modelRuntimeControllerProvider).status !=
        ModelRuntimeStatus.checking,
  );
  return container;
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var frame = 0; frame < 40; frame++) {
    if (condition()) {
      await tester.pump();
      return;
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for the model setup state.');
}

void main() {
  testWidgets(
    'selection starts download and cancellation leaves setup available',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = Directory.systemTemp;
      final downloadService = _TestDownloadService();
      final settingsRepository = _TestSettingsRepository();

      final container = await _pumpSetup(
        tester,
        directory: directory,
        downloadService: downloadService,
        settingsRepository: settingsRepository,
      );

      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.needsSetup,
      );
      expect(find.text('Gemma 4 E2B'), findsOneWidget);
      await tester.tap(find.text('Download model'));
      await tester.pump();
      expect(downloadService.attempts, 1);
      await downloadService.started.future;

      expect(downloadService.attempts, 1);
      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.downloading,
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Cancel download'), findsOneWidget);

      await tester.tap(find.text('Cancel download'));
      await _pumpUntil(
        tester,
        () =>
            container.read(modelRuntimeControllerProvider).status !=
            ModelRuntimeStatus.downloading,
      );

      expect(downloadService.cancelled, isTrue);
      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.needsSetup,
      );
      expect(find.text('Download model'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'offers retry after download failure and becomes ready on success',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = Directory.systemTemp;
      final downloadService = _TestDownloadService()
        ..failuresRemaining = 1
        ..release.complete();
      final settingsRepository = _TestSettingsRepository();

      final container = await _pumpSetup(
        tester,
        directory: directory,
        downloadService: downloadService,
        settingsRepository: settingsRepository,
      );

      await tester.tap(find.text('Download model'));
      await _pumpUntil(
        tester,
        () =>
            container.read(modelRuntimeControllerProvider).status ==
            ModelRuntimeStatus.failed,
      );
      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.failed,
      );
      expect(find.text('Retry download'), findsOneWidget);

      await tester.tap(find.text('Retry download'));
      await _pumpUntil(
        tester,
        () =>
            container.read(modelRuntimeControllerProvider).status ==
            ModelRuntimeStatus.ready,
      );

      expect(downloadService.attempts, 2);
      expect(
        container.read(modelRuntimeControllerProvider).status,
        ModelRuntimeStatus.ready,
      );

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
