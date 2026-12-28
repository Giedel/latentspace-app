import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

class ModelIntegrityVerifier {
  const ModelIntegrityVerifier({
    required this.expectedSizeBytes,
    required this.expectedSha256,
  });

  final int expectedSizeBytes;
  final String expectedSha256;

  Future<bool> verify(String path) {
    final expectedSize = expectedSizeBytes;
    final expectedDigest = expectedSha256;
    return Isolate.run(() => _verifyFile(path, expectedSize, expectedDigest));
  }
}

/// Runs all file operations and digest work in the verification isolate.
Future<bool> _verifyFile(
  String path,
  int expectedSizeBytes,
  String expectedSha256,
) async {
  final file = File(path);
  if (!await file.exists() || await file.length() != expectedSizeBytes) {
    return false;
  }

  // File.openRead streams 64 KiB blocks in the Dart VM. The SHA-256 sink
  // consumes each block incrementally, so memory use does not scale with the
  // 2.48 GB artifact size.
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString() == expectedSha256;
}
