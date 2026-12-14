import '../../../core/ai/runtime/model_manager/model_descriptor.dart';

/// Immutable state for the temporary AI Runtime test screen.
class AiRuntimeTestState {
  final List<ModelDescriptor> availableModels;
  final ModelDescriptor? selectedModel;
  final bool isImporting;
  final double importProgress;
  final String? importMessage;
  final bool isModelLoaded;
  final bool isLoadingModel;
  final bool isGenerating;
  final String streamedResponse;
  final String statusMessage;
  final String? errorMessage;

  const AiRuntimeTestState({
    this.availableModels = const [],
    this.selectedModel,
    this.isImporting = false,
    this.importProgress = 0.0,
    this.importMessage,
    this.isModelLoaded = false,
    this.isLoadingModel = false,
    this.isGenerating = false,
    this.streamedResponse = '',
    this.statusMessage = 'Idle. Ready to test.',
    this.errorMessage,
  });

  AiRuntimeTestState copyWith({
    List<ModelDescriptor>? availableModels,
    ModelDescriptor? Function()? selectedModel,
    bool? isImporting,
    double? importProgress,
    String? Function()? importMessage,
    bool? isModelLoaded,
    bool? isLoadingModel,
    bool? isGenerating,
    String? streamedResponse,
    String? statusMessage,
    String? Function()? errorMessage,
  }) {
    return AiRuntimeTestState(
      availableModels: availableModels ?? this.availableModels,
      selectedModel: selectedModel != null
          ? selectedModel()
          : this.selectedModel,
      isImporting: isImporting ?? this.isImporting,
      importProgress: importProgress ?? this.importProgress,
      importMessage: importMessage != null
          ? importMessage()
          : this.importMessage,
      isModelLoaded: isModelLoaded ?? this.isModelLoaded,
      isLoadingModel: isLoadingModel ?? this.isLoadingModel,
      isGenerating: isGenerating ?? this.isGenerating,
      streamedResponse: streamedResponse ?? this.streamedResponse,
      statusMessage: statusMessage ?? this.statusMessage,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
    );
  }
}
