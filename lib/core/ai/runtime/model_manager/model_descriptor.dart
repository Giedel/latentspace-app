/// Metadata describing a model file available for loading.
///
/// Each model is uniquely identified by its canonical [modelPath].
class ModelDescriptor {
  /// Unique identifier for this model (canonical file path).
  final String id;

  /// Human-readable display name shown in the UI.
  final String displayName;

  /// Absolute canonical path to the model file inside the app's internal storage.
  ///
  /// For LiteRT-LM: a `.litertlm` file.
  /// For llama.cpp:  a `.gguf` file.
  final String modelPath;

  /// Whether this model bundle includes an integrated MTP drafter.
  final bool includesMtpDrafter;

  const ModelDescriptor({
    required this.id,
    required this.displayName,
    required this.modelPath,
    this.includesMtpDrafter = false,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelDescriptor &&
          runtimeType == other.runtimeType &&
          modelPath == other.modelPath;

  @override
  int get hashCode => modelPath.hashCode;

  @override
  String toString() =>
      'ModelDescriptor(id=$id, displayName=$displayName, path=$modelPath, mtp=$includesMtpDrafter)';
}
