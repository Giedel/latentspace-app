import 'dart:async';
import 'dart:io';

import '../inference_coordinator.dart';
import '../../../startup/startup_timing.dart';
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
    this._startupTiming,
  }) : _verifier =
           integrityVerifier ??
           const ModelIntegrityVerifier(
             expectedSizeBytes: ModelArtifactConfig.expectedSizeBytes,
             expectedSha256: ModelArtifactConfig.sha256,
           );

  final ModelDownloadService _downloadService;
  final InferenceCoordinator _inferenceCoordinator;
  final ModelIntegrityVerifier _verifier;
  final StartupTiming? _startupTiming;
  final StreamController<ModelLifecycleState> _stateChanges =
      StreamController<ModelLifecycleState>.broadcast();
  ModelLifecycleState _state = const ModelLifecycleState.checking();

  StreamSubscription<ModelDownloadSnapshot>? _downloadSubscription;
  ModelDownloadLocation? _location;
  bool _initializationStarted = false;
  bool _verificationStarted = false;
  bool _integrityRetryAttempted = false;
  bool _disposed = false;
  int _verificationAttempt = 0;
  int _loadAttempt = 0;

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
    if (_disposed) return;
    _disposed = true;
    await _downloadSubscription?.cancel();
    await _stateChanges.close();
  }

  Future<void> initialize() async {
    if (_initializationStarted || _disposed) return;
    _initializationStarted = true;
    state = const ModelLifecycleState.checking();

    try {
      _location = await _downloadService.getLocation();
      if (_disposed) return;
      final installedFile = File(_location!.modelPath);
      if (await installedFile.exists()) {
        state = const ModelLifecycleState(
          phase: ModelLifecyclePhase.verifying,
          keepAppVisible: true,
        );
        bool verified;
        try {
          verified = await _verifyArtifact(installedFile.path);
        } catch (_) {
          if (_disposed) return;
          state = const ModelLifecycleState(
            phase: ModelLifecyclePhase.verificationFailed,
            message: 'The installed model could not be checked safely.',
          );
          return;
        }
        if (_disposed) return;
        if (verified) {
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
      if (_disposed) return;
      _setDownloadFailure(error.code);
    } catch (_) {
      if (_disposed) return;
      _setDownloadFailure('download');
    }
  }

  Future<void> retry() async {
    if (_disposed) return;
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
    if (_disposed) return;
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
    if (_disposed) return;

    state = const ModelLifecycleState(
      phase: ModelLifecyclePhase.downloading,
      totalBytes: ModelArtifactConfig.expectedSizeBytes,
    );
    try {
      final snapshot = await _downloadService.start();
      if (_disposed) return;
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
      if (_disposed) return;
      _setDownloadFailure(error.code);
    } catch (_) {
      if (_disposed) return;
      _setDownloadFailure('download');
    }
  }

  void _onDownloadSnapshot(ModelDownloadSnapshot snapshot) {
    if (_disposed) return;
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
      if (!await _verifyArtifact(location.temporaryPath)) {
        if (_disposed) return;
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
      if (_disposed) return;
      await File(location.temporaryPath).rename(location.modelPath);
      _integrityRetryAttempted = false;
      await _loadModel(location.modelPath);
    } catch (_) {
      if (_disposed) return;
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
      if (await _verifyArtifact(installedFile.path)) {
        if (_disposed) return;
        await _loadModel(installedFile.path, keepAppVisible: true);
        return;
      }
      if (_disposed) return;
      state = const ModelLifecycleState(
        phase: ModelLifecyclePhase.verificationFailed,
        message: 'The installed model could not be verified.',
      );
      if (await installedFile.exists()) await installedFile.delete();
      await _startDownload();
    } catch (_) {
      if (_disposed) return;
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
    if (_disposed) return;
    final attempt = ++_loadAttempt;
    final timer = Stopwatch()..start();
    _startupTiming?.mark('assistant.readiness.begin.attempt_$attempt');
    state = ModelLifecycleState(
      phase: ModelLifecyclePhase.loading,
      keepAppVisible: keepAppVisible,
    );
    try {
      await _inferenceCoordinator.loadModel(modelPath);
      if (_disposed) return;
      _startupTiming?.mark(
        'assistant.readiness.complete.attempt_$attempt',
        outcome: 'ready',
        durationMs: timer.elapsedMilliseconds,
      );
      state = const ModelLifecycleState(phase: ModelLifecyclePhase.ready);
    } catch (_) {
      if (_disposed) return;
      _startupTiming?.mark(
        'assistant.readiness.complete.attempt_$attempt',
        outcome: 'failed',
        durationMs: timer.elapsedMilliseconds,
      );
      state = ModelLifecycleState(
        phase: ModelLifecyclePhase.loadingFailed,
        keepAppVisible: keepAppVisible,
        message: 'The model could not be started. Try again.',
      );
    }
  }

  Future<bool> _verifyArtifact(String path) async {
    final attempt = ++_verificationAttempt;
    final timer = Stopwatch()..start();
    _startupTiming?.mark('model.integrity.verify.begin.attempt_$attempt');
    try {
      final verified = await _verifier.verify(path);
      _startupTiming?.mark(
        'model.integrity.verify.complete.attempt_$attempt',
        outcome: verified ? 'success' : 'failed',
        durationMs: timer.elapsedMilliseconds,
      );
      return verified;
    } catch (_) {
      _startupTiming?.mark(
        'model.integrity.verify.complete.attempt_$attempt',
        outcome: 'error',
        durationMs: timer.elapsedMilliseconds,
      );
      rethrow;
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
