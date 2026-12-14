import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/runtime/engines/litert/litert_engine.dart';
import '../../../core/ai/runtime/inference_coordinator.dart';
import '../../../core/ai/runtime/interfaces/inference_engine.dart';
import '../../../core/ai/runtime/model_manager/model_descriptor.dart';
import '../../../core/ai/runtime/model_manager/model_file_manager.dart';
import '../models/ai_runtime_test_state.dart';

/// Controller coordinating LiteRT-LM runtime testing actions and model file imports.
class AiRuntimeTestNotifier extends Notifier<AiRuntimeTestState> {
  static const _operation = InferenceOperation(
    id: 'ai_runtime_test',
    kind: InferenceOperationKind.runtimeTest,
  );

  final InferenceCoordinator _coordinator;
  final ModelFileManager _fileManager;
  StreamSubscription<ModelImportProgress>? _progressSub;
  StreamSubscription<String>? _generationSub;

  AiRuntimeTestNotifier({
    InferenceCoordinator? coordinator,
    InferenceEngine? engine,
    ModelFileManager? fileManager,
  }) : assert(
         coordinator == null || engine == null,
         'Provide either coordinator or engine, not both',
       ),
       _coordinator =
           coordinator ?? InferenceCoordinator(engine ?? LiteRtEngine()),
       _fileManager = fileManager ?? ModelFileManager();

  @override
  AiRuntimeTestState build() {
    ref.onDispose(() {
      _progressSub?.cancel();
      _generationSub?.cancel();
    });

    Future.microtask(() => refreshModels());
    return const AiRuntimeTestState();
  }

  /// Deduplicates models by their canonical modelPath.
  List<ModelDescriptor> _deduplicateModels(List<ModelDescriptor> rawModels) {
    return {
      for (final m in rawModels)
        if (m.modelPath.isNotEmpty) m.modelPath: m,
    }.values.toList();
  }

  /// Refreshes the list of locally imported models, preserving valid selection.
  Future<void> refreshModels() async {
    try {
      final rawModels = await _fileManager.listImportedModels();
      final distinctModels = _deduplicateModels(rawModels);
      final currentSelected = state.selectedModel;
      final nextSelected =
          distinctModels
              .where((m) => m.modelPath == currentSelected?.modelPath)
              .firstOrNull ??
          distinctModels.firstOrNull;

      state = state.copyWith(
        availableModels: distinctModels,
        selectedModel: () => nextSelected,
      );
    } catch (e) {
      state = state.copyWith(errorMessage: () => 'Failed listing models: $e');
    }
  }

  /// Selects a model by its canonical path.
  void selectModelByPath(String path) {
    final match = state.availableModels
        .where((m) => m.modelPath == path)
        .firstOrNull;
    if (match != null) {
      state = state.copyWith(selectedModel: () => match);
    }
  }

  /// Sets the currently selected model for loading.
  void selectModel(ModelDescriptor? model) {
    if (model == null) {
      state = state.copyWith(selectedModel: () => null);
      return;
    }
    final match = state.availableModels
        .where((m) => m.modelPath == model.modelPath)
        .firstOrNull;
    state = state.copyWith(selectedModel: () => match ?? model);
  }

  /// Launches the Android SAF picker to select and copy a `.litertlm` file.
  Future<void> pickAndImportModel() async {
    if (state.isImporting) return;

    state = state.copyWith(
      isImporting: true,
      importProgress: 0.0,
      importMessage: () => 'Opening file picker...',
      errorMessage: () => null,
    );

    _progressSub?.cancel();
    _progressSub = _fileManager.progressStream.listen(
      (event) {
        state = state.copyWith(
          importProgress: event.progress,
          importMessage: () => event.message,
        );
      },
      onError: (dynamic error) {
        state = state.copyWith(
          isImporting: false,
          errorMessage: () => 'Import progress error: $error',
        );
      },
    );

    try {
      final imported = await _fileManager.pickAndImportModel();
      if (imported != null) {
        final rawModels = await _fileManager.listImportedModels();
        final distinctModels = _deduplicateModels([...rawModels, imported]);
        final selected =
            distinctModels
                .where((m) => m.modelPath == imported.modelPath)
                .firstOrNull ??
            imported;

        state = state.copyWith(
          availableModels: distinctModels,
          isImporting: false,
          importProgress: 1.0,
          selectedModel: () => selected,
          statusMessage: 'Model imported successfully: ${selected.displayName}',
          importMessage: () => null,
        );
      } else {
        state = state.copyWith(
          isImporting: false,
          statusMessage: 'Import cancelled by user.',
          importMessage: () => null,
        );
      }
    } catch (e) {
      state = state.copyWith(
        isImporting: false,
        errorMessage: () => 'Import failed: $e',
        importMessage: () => null,
      );
    } finally {
      _progressSub?.cancel();
    }
  }

  /// Loads the selected model into the LiteRT-LM runtime off the UI thread.
  Future<void> loadModel() async {
    final model = state.selectedModel;
    if (model == null) {
      state = state.copyWith(
        errorMessage: () =>
            'No model selected. Please import or select a model first.',
      );
      return;
    }

    state = state.copyWith(
      isLoadingModel: true,
      errorMessage: () => null,
      statusMessage: 'Loading ${model.displayName}...',
    );

    try {
      await _coordinator.loadModel(model.modelPath);
      state = state.copyWith(
        isLoadingModel: false,
        isModelLoaded: true,
        statusMessage: 'Model loaded: ${model.displayName}',
      );
    } on InferenceEngineException catch (e) {
      state = state.copyWith(
        isLoadingModel: false,
        isModelLoaded: false,
        errorMessage: () => '[${e.code}] ${e.message}',
        statusMessage: 'Failed to load model.',
      );
    } catch (e) {
      state = state.copyWith(
        isLoadingModel: false,
        isModelLoaded: false,
        errorMessage: () => 'Unexpected load error: $e',
        statusMessage: 'Failed to load model.',
      );
    }
  }

  /// Unloads the model and releases native resources.
  Future<void> unloadModel() async {
    state = state.copyWith(statusMessage: 'Unloading model...');
    try {
      await _coordinator.unloadModel();
      state = state.copyWith(
        isModelLoaded: false,
        statusMessage: 'Model unloaded. Resources released.',
      );
    } catch (e) {
      state = state.copyWith(
        isModelLoaded: false,
        errorMessage: () => 'Error unloading: $e',
      );
    }
  }

  /// Starts asynchronous generation and streams tokens live into state.
  Future<void> generate(String prompt) async {
    if (!state.isModelLoaded) {
      state = state.copyWith(
        errorMessage: () => 'Model is not loaded. Click Load Model first.',
      );
      return;
    }
    if (state.isGenerating) {
      state = state.copyWith(errorMessage: () => 'Generation already active.');
      return;
    }
    if (prompt.trim().isEmpty) {
      state = state.copyWith(errorMessage: () => 'Prompt cannot be empty.');
      return;
    }

    state = state.copyWith(
      isGenerating: true,
      streamedResponse: '',
      errorMessage: () => null,
      statusMessage: 'Generating response...',
    );

    _generationSub?.cancel();
    final buffer = StringBuffer();

    try {
      final stream = _coordinator.generate(
        operation: _operation,
        prompt: prompt,
      );
      _generationSub = stream.listen(
        (token) {
          buffer.write(token);
          state = state.copyWith(
            streamedResponse: buffer.toString(),
            statusMessage: 'Streaming output (${buffer.length} chars)...',
          );
        },
        onError: (dynamic error) {
          state = state.copyWith(
            isGenerating: false,
            errorMessage: () => 'Generation stream error: $error',
            statusMessage: 'Generation terminated with error.',
          );
        },
        onDone: () {
          state = state.copyWith(
            isGenerating: false,
            statusMessage: 'Generation completed successfully.',
          );
        },
        cancelOnError: true,
      );
    } on InferenceEngineException catch (e) {
      state = state.copyWith(
        isGenerating: false,
        errorMessage: () => '[${e.code}] ${e.message}',
        statusMessage: 'Generation failed to start.',
      );
    } catch (e) {
      state = state.copyWith(
        isGenerating: false,
        errorMessage: () => 'Unexpected generation error: $e',
        statusMessage: 'Generation failed to start.',
      );
    }
  }

  /// Cancels in-progress generation immediately.
  Future<void> cancelGeneration() async {
    if (!state.isGenerating) return;

    state = state.copyWith(statusMessage: 'Cancelling generation...');
    try {
      await _coordinator.cancel(_operation);
      _generationSub?.cancel();
      state = state.copyWith(
        isGenerating: false,
        statusMessage: 'Generation cancelled by user.',
      );
    } catch (e) {
      state = state.copyWith(
        isGenerating: false,
        errorMessage: () => 'Cancellation error: $e',
      );
    }
  }

  /// Clears the currently displayed response text.
  void clearResponse() {
    state = state.copyWith(streamedResponse: '');
  }

  /// Clears active error notification.
  void clearError() {
    state = state.copyWith(errorMessage: () => null);
  }
}

/// Riverpod provider exposing the AI Runtime Test controller.
final aiRuntimeTestControllerProvider =
    NotifierProvider<AiRuntimeTestNotifier, AiRuntimeTestState>(
      AiRuntimeTestNotifier.new,
    );
