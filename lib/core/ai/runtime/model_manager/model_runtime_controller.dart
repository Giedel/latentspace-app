import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/database_providers.dart';
import '../../../services/service_providers.dart';
import '../interfaces/inference_engine.dart';
import 'model_catalog.dart';
import 'model_download_service.dart';
import 'model_file_manager.dart';
import 'model_runtime_state.dart';
import 'supported_model.dart';

class ModelRuntimeController extends Notifier<ModelRuntimeState> {
  Future<void>? _initialization;
  Future<void>? _installation;
  bool _initialized = false;

  @override
  ModelRuntimeState build() => const ModelRuntimeState();

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    final active = _initialization;
    if (active != null) return active;

    state = const ModelRuntimeState(status: ModelRuntimeStatus.checking);
    final operation = _initialize().whenComplete(() {
      _initialized = true;
      _initialization = null;
    });
    _initialization = operation;
    return operation;
  }

  Future<void> retry() {
    final installation = _installation;
    if (installation != null) return installation;
    _initialized = false;
    return initialize();
  }

  Future<void> installModel(String modelId) {
    final model = _modelById(modelId);
    if (model == null) {
      throw ArgumentError.value(modelId, 'modelId', 'Unsupported model ID');
    }

    final initialization = _initialization;
    if (initialization != null) {
      return initialization.then((_) => installModel(modelId));
    }

    final active = _installation;
    if (active != null) return active;

    final previousState = state;
    _initialized = false;
    state = ModelRuntimeState(
      status: ModelRuntimeStatus.checking,
      selectedModelId: model.id,
      selectedModelName: model.displayName,
    );
    final operation = _install(model, previousState: previousState)
        .whenComplete(() {
          _initialized = state.status == ModelRuntimeStatus.ready;
          _installation = null;
        });
    _installation = operation;
    return operation;
  }

  void cancelDownload() {
    ref.read(modelDownloadServiceProvider).cancelDownload();
  }

  Future<void> _initialize() async {
    String? selectedModelId;
    String? selectedModelName;
    try {
      selectedModelId = await ref
          .read(settingsRepositoryProvider)
          .getSelectedModelId();
      if (selectedModelId == null) {
        state = const ModelRuntimeState(status: ModelRuntimeStatus.needsSetup);
        return;
      }

      final model = _modelById(selectedModelId);
      if (model == null) {
        state = const ModelRuntimeState(status: ModelRuntimeStatus.needsSetup);
        return;
      }
      selectedModelName = model.displayName;
      state = _stateFor(model, ModelRuntimeStatus.checking);

      final fileManager = ref.read(modelFileManagerProvider);
      final deviceProblem = _deviceProblem(
        model,
        await fileManager.getDeviceProfile(),
      );
      if (deviceProblem != null) {
        state = _failed(model, deviceProblem);
        return;
      }

      final modelPath = await _findInstalledModelPath(model);
      if (modelPath == null) {
        state = _failed(
          model,
          'The selected model file is missing. Download it again from model setup.',
        );
        return;
      }

      final file = File(modelPath);
      if (!await file.exists()) {
        state = _failed(
          model,
          'The selected model file is missing. Download it again from model setup.',
        );
        return;
      }
      if (await file.length() != model.fileSizeBytes) {
        state = _failed(
          model,
          'The selected model file is incomplete or damaged. Download it again from model setup.',
        );
        return;
      }

      await _loadModel(model, modelPath);
    } on Object catch (error) {
      state = ModelRuntimeState(
        status: ModelRuntimeStatus.failed,
        selectedModelId: selectedModelId,
        selectedModelName: selectedModelName,
        errorMessage: _safeErrorMessage(error),
      );
    }
  }

  Future<void> _install(
    SupportedModel model, {
    required ModelRuntimeState previousState,
  }) async {
    try {
      final fileManager = ref.read(modelFileManagerProvider);
      final deviceProblem = _deviceProblem(
        model,
        await fileManager.getDeviceProfile(),
      );
      if (deviceProblem != null) {
        state = _failed(model, deviceProblem);
        return;
      }

      final directory = Directory(await fileManager.getModelDirectoryPath());
      state = _stateFor(model, ModelRuntimeStatus.downloading);
      final file = await ref
          .read(modelDownloadServiceProvider)
          .download(
            model,
            directory,
            onProgress: (progress) {
              state = ModelRuntimeState(
                status: ModelRuntimeStatus.downloading,
                selectedModelId: model.id,
                selectedModelName: model.displayName,
                downloadProgress: progress,
              );
            },
          );

      await ref.read(settingsRepositoryProvider).setSelectedModelId(model.id);
      await _loadModel(model, file.path);
    } on ModelDownloadCancelledException {
      state = previousState.status == ModelRuntimeStatus.ready
          ? previousState
          : const ModelRuntimeState(status: ModelRuntimeStatus.needsSetup);
    } on Object catch (error) {
      state = _failed(model, _safeErrorMessage(error));
    }
  }

  Future<void> _loadModel(SupportedModel model, String path) async {
    state = _stateFor(model, ModelRuntimeStatus.loading);
    await ref.read(inferenceCoordinatorProvider).loadModel(path);
    state = _stateFor(model, ModelRuntimeStatus.ready);
  }

  Future<String?> _findInstalledModelPath(SupportedModel model) async {
    final fileName = model.artifactUri.pathSegments.last;
    final files = await ref.read(modelFileManagerProvider).listImportedModels();
    for (final file in files) {
      if (file.displayName == fileName ||
          file.modelPath.endsWith('/$fileName')) {
        return file.modelPath;
      }
    }
    return null;
  }

  String? _deviceProblem(SupportedModel model, ModelDeviceProfile profile) {
    final androidSupported = ModelCatalog.modelsForAndroidApi(
      profile.androidApiLevel,
    ).any((entry) => entry.id == model.id);
    if (!androidSupported) {
      return 'This model requires Android 7.0 or later. Update Android or choose another model.';
    }
    if (profile.isLowRamDevice ||
        profile.availablePhysicalMemoryBytes < model.estimatedPeakMemoryBytes) {
      return 'There is not enough available physical memory to load this model. Close other apps and retry.';
    }
    return null;
  }

  SupportedModel? _modelById(String id) {
    for (final model in ModelCatalog.models) {
      if (model.id == id) return model;
    }
    return null;
  }

  ModelRuntimeState _stateFor(
    SupportedModel model,
    ModelRuntimeStatus status,
  ) => ModelRuntimeState(
    status: status,
    selectedModelId: model.id,
    selectedModelName: model.displayName,
  );

  ModelRuntimeState _failed(SupportedModel model, String message) =>
      ModelRuntimeState(
        status: ModelRuntimeStatus.failed,
        selectedModelId: model.id,
        selectedModelName: model.displayName,
        errorMessage: message,
      );

  String _safeErrorMessage(Object error) {
    if (error is ModelDownloadException) return error.message;
    if (error is PlatformException) {
      return 'Unable to check model files or device resources. Retry or open troubleshooting settings.';
    }
    if (error is InferenceEngineException) {
      final code = error.code.toUpperCase();
      if (code.contains('MEMORY') || code.contains('OUT_OF_MEMORY')) {
        return 'The device ran out of memory while loading the model. Close other apps and retry.';
      }
      if (code.contains('FILE_NOT_FOUND') || code.contains('MODEL_MISSING')) {
        return 'The selected model file is missing. Download it again from model setup.';
      }
    }
    return 'The assistant could not load this model. Check available memory and storage, then retry or open troubleshooting settings.';
  }
}

final modelRuntimeControllerProvider =
    NotifierProvider<ModelRuntimeController, ModelRuntimeState>(
      ModelRuntimeController.new,
    );
