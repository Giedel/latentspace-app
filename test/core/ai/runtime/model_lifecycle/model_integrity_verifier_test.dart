import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latentspace/core/ai/runtime/model_lifecycle/model_integrity_verifier.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('model-integrity-');
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test(
    'accepts only an existing file with the expected size and SHA-256',
    () async {
      final bytes = [1, 2, 3, 4, 5];
      final file = File('${directory.path}/model.litertlm');
      await file.writeAsBytes(bytes);
      final verifier = ModelIntegrityVerifier(
        expectedSizeBytes: bytes.length,
        expectedSha256: sha256.convert(bytes).toString(),
      );

      expect(await verifier.verify(file.path), isTrue);
      expect(
        await verifier.verify('${directory.path}/missing.litertlm'),
        isFalse,
      );
    },
  );

  test('rejects a size mismatch before accepting the digest', () async {
    final file = File('${directory.path}/model.litertlm');
    await file.writeAsBytes([1, 2, 3]);
    final verifier = ModelIntegrityVerifier(
      expectedSizeBytes: 4,
      expectedSha256: sha256.convert([1, 2, 3]).toString(),
    );

    expect(await verifier.verify(file.path), isFalse);
  });

  test('rejects a checksum mismatch', () async {
    final file = File('${directory.path}/model.litertlm');
    await file.writeAsBytes([1, 2, 3]);
    final verifier = ModelIntegrityVerifier(
      expectedSizeBytes: 3,
      expectedSha256: sha256.convert([3, 2, 1]).toString(),
    );

    expect(await verifier.verify(file.path), isFalse);
  });

  test(
    'verifies a multi-chunk file through the background hash path',
    () async {
      final bytes = List<int>.generate(1024 * 1024, (index) => index % 251);
      final file = File('${directory.path}/multi-chunk.litertlm');
      await file.writeAsBytes(bytes);
      final verifier = ModelIntegrityVerifier(
        expectedSizeBytes: bytes.length,
        expectedSha256: sha256.convert(bytes).toString(),
      );

      expect(await verifier.verify(file.path), isTrue);
    },
  );
}
