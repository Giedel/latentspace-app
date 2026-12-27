import 'dart:async';
import 'dart:io';

import '../inference_coordinator.dart';
import 'model_artifact_config.dart';
import 'model_download_service.dart';
import 'model_integrity_verifier.dart';
import 'model_lifecycle_state.dart';

/// Coordinates installation and readiness while leaving runtime ownership in
/// [InferenceCoordinator].
class ModelLifecycleManager {
  ModelLifecycleManager({
    required this._downloadService,
    required this._inferenceCoordinator,
    ModelIntegrityVerifier? integrityVerifier,
  }) : _verifier =
           integrityVerifier ??
           const ModelIntegrityVerifier(
             expectedSizeBytes: ModelArtifactConfig.expectedSizeBytes,
             expectedSha256: ModelArtifactConfig.sha256,
           );

  final ModelDownloadService _downloadService;
  final InferenceCoordinator _inferenceCoordinator;
  final ModelIntegrityVerifier _verifier;
  final StreamController<ModelLifecycleState> _stateChanges =
      StreamController<ModelLifecycleState>.broadcast();
  ModelLifecycleState _state = const ModelLifecycleState.checking();

  StreamSubscription<ModelDownloadSnapshot>? _downloadSubscription;
  ModelDownloadLocation? _location;
  bool _initializationStarted = false;
  bool _verificationStarted = false;
  bool _integrityRetryAttempted = false;

  ModelLifecycleState get state => _state;
  Stream<ModelLifecycleState> get states => Stream.multi((controller) {
    final subscription = _stateChanges.stream.listen(controller.add);
    controller.add(_state);
    controller.onCancel = subscription.cancel;
  });

  set state(ModelLifecycleState value) {
    _state = value;
    if (!_stateChanges.isClosed) _stateChanges.add(value);
  }

  Future<void> dispose() async {
    await _downloadSubscription?.cancel();
    await _stateChanges.close();
  }

  Future<void> initialize() async {
    if (_initializationStarted) return;
    _initializationStarted = true;
    state = const ModelLifecycleState.checking();

    try {
      _location = await _downloadService.getLocation();
      final installedFile = File(_location!.modelPath);
      if (await installedFile.exists()) {
        state = const ModelLifecycleState(
          phase: ModelLifecyclePhase.verifying,
          keepAppVisible: true,
        );
        if (await _verifier.verify(installedFile.path)) {
          await _loadModel(installedFile.path, keepAppVisible: true);
        } else {
          state = const ModelLifecycleState(
            phase: ModelLifecyclePhase.verificationFailed,
            message: 'The installed model could not be verified.',
          );
          await installedFile.delete();
          _listenForDownloadState();
          await _startDownload();
        }
        return;
      }

      _listenForDownloadState();
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.notInstalled,
      );
      await _startDownload();
    } on ModelDownloadException catch (error) {
      _setDownloadFailure(error.code);
    } catch (_) {
      _setDownloadFailure('download');
    }
  }

  Future<void> retry() async {
    switch (state.phase) {
      case ModelLifecyclePhase.loadingFailed:
        final location = _location;
        if (location != null) {
          await _loadModel(
            location.modelPath,
            keepAppVisible: state.keepAppVisible,
          );
        }
        return;
      case ModelLifecyclePhase.downloadFailed:
      case ModelLifecyclePhase.verificationFailed:
      case ModelLifecyclePhase.insufficientStorage:
        await _startDownload(
          clearTemporaryFile:
              state.phase == ModelLifecyclePhase.verificationFailed,
        );
        return;
      case ModelLifecyclePhase.checkingInstallation:
      case ModelLifecyclePhase.notInstalled:
      case ModelLifecyclePhase.verifying:
      case ModelLifecyclePhase.loading:
      case ModelLifecyclePhase.ready:
        return;
      case ModelLifecyclePhase.downloading:
        if (state.downloadStatus == 'waitingForConnection') {
          await _startDownload();
        }
        return;
    }
  }

  void _listenForDownloadState() {
    _downloadSubscription ??= _downloadService.watch().listen(
      _onDownloadSnapshot,
      onError: (_) => _setDownloadFailure('download'),
    );
  }

  Future<void> _startDownload({bool clearTemporaryFile = false}) async {
    final location = _location;
    if (location == null) {
      _initializationStarted = false;
      await initialize();
      return;
    }
    if (clearTemporaryFile) {
      final temporary = File(location.temporaryPath);
      if (await temporary.exists()) await temporary.delete();
    }

    state = const ModelLifecycleState(
      phase: ModelLifecyclePhase.downloading,
      totalBytes: ModelArtifactConfig.expectedSizeBytes,
    );
    try {
      final snapshot = await _downloadService.start();
      if (snapshot.isInsufficientStorage) {
        state = const ModelLifecycleState(
          phase: ModelLifecyclePhase.insufficientStorage,
          message: 'There is not enough free space to install the model.',
        );
      } else if (snapshot.status == 'failed') {
        _setDownloadFailure(snapshot.errorCode);
      } else if (snapshot.isInstalled) {
        await _verifyInstalledModel(location);
      } else if (snapshot.isSucceeded) {
        await _verifyAndInstall(location);
      } else {
        _onDownloadSnapshot(snapshot);
      }
    } on ModelDownloadException catch (error) {
      _setDownloadFailure(error.code);
    } catch (_) {
      _setDownloadFailure('download');
    }
  }

  void _onDownloadSnapshot(ModelDownloadSnapshot snapshot) {
    if (snapshot.isActive) {
      state = ModelLifecycleState(
        phase: ModelLifecyclePhase.downloading,
        downloadedBytes: snapshot.downloadedBytes,
        totalBytes:
            snapshot.totalBytes ?? ModelArtifactConfig.expectedSizeBytes,
        downloadStatus: snapshot.status,
      );
    } else if (snapshot.isSucceeded) {
      final location = _location;
      if (location != null) unawaited(_verifyAndInstall(location));
    } else if (snapshot.isInstalled) {
      final location = _location;
      if (location != null) unawaited(_verifyInstalledModel(location));
    } else if (snapshot.isInsufficientStorage) {
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.insufficientStorage,
        message: 'There is not enough free space to install the model.',
      );
    } else if (snapshot.status == 'failed') {
      _setDownloadFailure(snapshot.errorCode);
    }
  }

  Future<void> _verifyAndInstall(ModelDownloadLocation location) async {
    if (_verificationStarted) return;
    _verificationStarted = true;
    state = const ModelLifecycleState(phase: ModelLifecyclePhase.verifying);
    try {
      if (!await _verifier.verify(location.temporaryPath)) {
        state = const ModelLifecycleState(
          phase: ModelLifecyclePhase.verificationFailed,
          message: 'The downloaded model did not pass its integrity check.',
        );
        if (!_integrityRetryAttempted) {
          _integrityRetryAttempted = true;
          await _startDownload(clearTemporaryFile: true);
        }
        return;
      }
      await File(location.temporaryPath).rename(location.modelPath);
      _integrityRetryAttempted = false;
      await _loadModel(location.modelPath);
    } catch (_) {
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.verificationFailed,
        message: 'The downloaded model could not be installed safely.',
      );
    } finally {
      _verificationStarted = false;
    }
  }

  Future<void> _verifyInstalledModel(ModelDownloadLocation location) async {
    if (_verificationStarted) return;
    _verificationStarted = true;
    final installedFile = File(location.modelPath);
    state = const ModelLifecycleState(
      phase: ModelLifecyclePhase.verifying,
      keepAppVisible: true,
    );
    try {
      if (await _verifier.verify(installedFile.path)) {
        await _loadModel(installedFile.path, keepAppVisible: true);
        return;
      }
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.verificationFailed,
        message: 'The installed model could not be verified.',
      );
      if (await installedFile.exists()) await installedFile.delete();
      await _startDownload();
    } catch (_) {
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.verificationFailed,
        message: 'The installed model could not be checked safely.',
      );
    } finally {
      _verificationStarted = false;
    }
  }

  Future<void> _loadModel(
    String modelPath, {
    bool keepAppVisible = false,
  }) async {
    state = ModelLifecycleState(
      phase: ModelLifecyclePhase.loading,
      keepAppVisible: keepAppVisible,
    );
    try {
      await _inferenceCoordinator.loadModel(modelPath);
      state = const ModelLifecycleState(phase: ModelLifecyclePhase.ready);
    } catch (_) {
      state = ModelLifecycleState(
        phase: ModelLifecyclePhase.loadingFailed,
        keepAppVisible: keepAppVisible,
        message: 'The model could not be started. Try again.',
      );
    }
  }

  void _setDownloadFailure(String? code) {
    if (code == 'storage') {
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.insufficientStorage,
        message: 'There is not enough free space to install the model.',
      );
      return;
    }
    state = const ModelLifecycleState(
      phase: ModelLifecyclePhase.downloadFailed,
      message: 'The model could not be downloaded. Check your connection and try again.',
    );
  }
}
