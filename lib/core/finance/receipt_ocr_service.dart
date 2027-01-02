import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Error categories reported by [ReceiptOcrService].
enum ReceiptOcrErrorCode { unavailable, noTextFound, failed }

/// Typed, content-free error raised during on-device receipt OCR.
class ReceiptOcrException implements Exception {
  const ReceiptOcrException(this.code, this.message);

  final ReceiptOcrErrorCode code;
  final String message;

  @override
  String toString() => 'ReceiptOcrException(${code.name}): $message';
}

/// Extracts plain text from a local receipt image path on the device.
abstract interface class ReceiptOcrService {
  Future<String> recognizeText(String imagePath);
}

/// On-device ML Kit Latin text recognizer.
///
/// Receipt images are processed locally and never uploaded.
class MlKitReceiptOcrService implements ReceiptOcrService {
  const MlKitReceiptOcrService();

  @override
  Future<String> recognizeText(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);
      final text = recognized.text.trim();
      if (text.isEmpty) {
        throw const ReceiptOcrException(
          ReceiptOcrErrorCode.noTextFound,
          'No text was found on that image. Try a clearer, well-lit photo.',
        );
      }
      return text;
    } on ReceiptOcrException {
      rethrow;
    } on UnsupportedError {
      throw const ReceiptOcrException(
        ReceiptOcrErrorCode.unavailable,
        'Receipt scanning is not supported on this device.',
      );
    } catch (_) {
      throw const ReceiptOcrException(
        ReceiptOcrErrorCode.failed,
        'Could not read text from that image. Please try again.',
      );
    } finally {
      await recognizer.close();
    }
  }
}
