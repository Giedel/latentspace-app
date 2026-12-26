/// A verified model artifact available for installation.
final class SupportedModel {
  const SupportedModel({
    required this.id,
    required this.displayName,
    required this.artifactUri,
    required this.fileSizeBytes,
    required this.sha256,
    required this.licenseId,
    required this.licenseUri,
    required this.minimumAndroidApi,
    required this.estimatedPeakMemoryBytes,
  });

  final String id;
  final String displayName;
  final Uri artifactUri;
  final int fileSizeBytes;
  final String sha256;
  final String licenseId;
  final Uri licenseUri;
  final int minimumAndroidApi;
  final int estimatedPeakMemoryBytes;
}
