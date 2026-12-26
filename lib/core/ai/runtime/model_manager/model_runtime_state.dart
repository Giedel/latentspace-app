import 'model_download_service.dart';

enum ModelRuntimeStatus {
  checking,
  needsSetup,
  downloading,
  loading,
  ready,
  failed,
}

class ModelRuntimeState {
  const ModelRuntimeState({
    this.status = ModelRuntimeStatus.checking,
    this.selectedModelId,
    this.selectedModelName,
    this.downloadProgress,
    this.errorMessage,
  });

  final ModelRuntimeStatus status;
  final String? selectedModelId;
  final String? selectedModelName;
  final ModelDownloadProgress? downloadProgress;
  final String? errorMessage;

  bool get canRetry => status == ModelRuntimeStatus.failed;
}
