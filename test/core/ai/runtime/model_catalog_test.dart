import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/model_manager/model_catalog.dart';

void main() {
  group('ModelCatalog', () {
    test('provides the pinned Gemma 4 E2B LiteRT-LM artifact', () {
      final model = ModelCatalog.models.single;

      expect(model.id, 'gemma-4-e2b-it');
      expect(model.displayName, 'Gemma 4 E2B');
      expect(
        model.artifactUri.toString(),
        'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/'
        'resolve/ee5aff3ceb300961612fa38b314dd4ff8dfabea0/'
        'gemma-4-E2B-it.litertlm',
      );
      expect(model.artifactUri.scheme, 'https');
      expect(model.fileSizeBytes, 2481831936);
      expect(
        model.sha256,
        '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415',
      );
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(model.sha256), isTrue);
      expect(model.licenseId, 'Apache-2.0');
      expect(
        model.licenseUri.toString(),
        'https://ai.google.dev/gemma/docs/gemma_4_license',
      );
      expect(model.minimumAndroidApi, 24);
      expect(model.estimatedPeakMemoryBytes, 2700000000);
    });

    test('does not offer the model below its minimum Android API', () {
      expect(ModelCatalog.modelsForAndroidApi(23), isEmpty);
      expect(ModelCatalog.modelsForAndroidApi(24), hasLength(1));
    });

    test('does not expose a mutable catalog list', () {
      expect(() => ModelCatalog.models.clear(), throwsUnsupportedError);
    });
  });
}
