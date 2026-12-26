import 'supported_model.dart';

abstract final class ModelCatalog {
  static final List<SupportedModel> models = List.unmodifiable([
    SupportedModel(
      id: 'gemma-4-e2b-it',
      displayName: 'Gemma 4 E2B',
      artifactUri: Uri.https(
        'huggingface.co',
        '/litert-community/gemma-4-E2B-it-litert-lm/resolve/'
            'ee5aff3ceb300961612fa38b314dd4ff8dfabea0/'
            'gemma-4-E2B-it.litertlm',
      ),
      fileSizeBytes: 2481831936,
      sha256:
          '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415',
      licenseId: 'Apache-2.0',
      licenseUri: Uri.https('ai.google.dev', '/gemma/docs/gemma_4_license'),
      minimumAndroidApi: 24,
      estimatedPeakMemoryBytes: 2700000000,
    ),
  ]);

  static List<SupportedModel> modelsForAndroidApi(int apiLevel) =>
      List.unmodifiable(
        models.where((model) => apiLevel >= model.minimumAndroidApi),
      );
}
