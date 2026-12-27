enum ModelLifecyclePhase {
  checkingInstallation,
  notInstalled,
  downloading,
  verifying,
  loading,
  ready,
  downloadFailed,
  verificationFailed,
  loadingFailed,
  insufficientStorage,
}

class ModelLifecycleState {
  const ModelLifecycleState({
    required this.phase,
    this.downloadedBytes = 0,
    this.totalBytes,
    this.downloadStatus,
    this.keepAppVisible = false,
    this.message,
  });

  const ModelLifecycleState.checking()
    : this(phase: ModelLifecyclePhase.checkingInstallation);

  final ModelLifecyclePhase phase;
  final int downloadedBytes;
  final int? totalBytes;
  final String? downloadStatus;
  final bool keepAppVisible;
  final String? message;

  double? get progress {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (downloadedBytes / total).clamp(0.0, 1.0);
  }

  bool get isReady => phase == ModelLifecyclePhase.ready;

  ModelLifecycleState copyWith({
    ModelLifecyclePhase? phase,
    int? downloadedBytes,
    int? totalBytes,
    String? downloadStatus,
    bool? keepAppVisible,
    String? message,
    bool clearMessage = false,
  }) {
    return ModelLifecycleState(
      phase: phase ?? this.phase,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadStatus: downloadStatus ?? this.downloadStatus,
      keepAppVisible: keepAppVisible ?? this.keepAppVisible,
      message: clearMessage ? null : message ?? this.message,
    );
  }
}
