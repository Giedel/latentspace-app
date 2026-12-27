import 'dart:io';

import 'package:crypto/crypto.dart';

class ModelIntegrityVerifier {
  const ModelIntegrityVerifier({
    required this.expectedSizeBytes,
    required this.expectedSha256,
  });

  final int expectedSizeBytes;
  final String expectedSha256;

  Future<bool> verify(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() != expectedSizeBytes) {
      return false;
    }
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == expectedSha256;
  }
}
