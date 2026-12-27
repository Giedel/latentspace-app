import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_artifact_config.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_lifecycle_state.dart';

void main() {
  group('ModelArtifactConfig', () {
    test('pins the official model artifact and integrity metadata', () {
      expect(ModelArtifactConfig.fileName, 'gemma-4-E2B-it.litertlm');
      expect(
        ModelArtifactConfig.repository,
        'litert-community/gemma-4-E2B-it-litert-lm',
      );
      expect(
        ModelArtifactConfig.revision,
        'ee5aff3ceb300961612fa38b314dd4ff8dfabea0',
      );
      expect(ModelArtifactConfig.expectedSizeBytes, 2481831936);
      expect(
        ModelArtifactConfig.sha256,
        '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415',
      );
      expect(ModelArtifactConfig.license, 'Apache-2.0');
      expect(
        ModelArtifactConfig.downloadUrl,
        contains(ModelArtifactConfig.revision),
      );
    });
  });

  group('ModelLifecycleState', () {
    test('starts in checking and derives bounded download progress', () {
      const checking = ModelLifecycleState.checking();
      expect(checking.phase, ModelLifecyclePhase.checkingInstallation);
      expect(checking.progress, isNull);

      const downloading = ModelLifecycleState(
        phase: ModelLifecyclePhase.downloading,
        downloadedBytes: 25,
        totalBytes: 100,
      );
      expect(downloading.progress, 0.25);
      expect(
        downloading.copyWith(phase: ModelLifecyclePhase.verifying).progress,
        0.25,
      );
    });

    test('unknown totals remain indeterminate and progress is clamped', () {
      expect(
        const ModelLifecycleState(
          phase: ModelLifecyclePhase.downloading,
          downloadedBytes: 10,
        ).progress,
        isNull,
      );
      expect(
        const ModelLifecycleState(
          phase: ModelLifecyclePhase.downloading,
          downloadedBytes: 150,
          totalBytes: 100,
        ).progress,
        1.0,
      );
    });
  });
}
