import 'mlkit_ocr_engine.dart';
import 'image_preprocessing.dart';
import 'ocr_validation.dart';

class MeterOcrResult {
  final double? reading;
  final String rawText;
  final String? errorMessage;
  final String processedImagePath;

  MeterOcrResult({
    this.reading,
    required this.rawText,
    this.errorMessage,
    required this.processedImagePath,
  });
}

class MeterOcrService {
  final MlKitOcrEngine _engine = MlKitOcrEngine();

  /// Quét từ ảnh gốc toàn cảnh: auto-crop vùng trung tâm 4:1 trước khi OCR.
  Future<MeterOcrResult> extractReading(String imagePath) =>
      _extract(imagePath, autoCrop: true);

  /// Quét từ vùng ảnh người dùng đã tự crop: bỏ qua auto-crop, chỉ enhance + deskew.
  Future<MeterOcrResult> extractFromCroppedRegion(String imagePath) =>
      _extract(imagePath, autoCrop: false);

  Future<MeterOcrResult> _extract(String imagePath, {required bool autoCrop}) async {
    // 1. Enhance: grayscale + contrast 1.3 (+ auto-crop center 4:1 nếu cần)
    final enhancedPath = autoCrop
        ? await ImagePreprocessor.enhanceForMeter(imagePath)
        : await ImagePreprocessor.enhanceForMeterNoCrop(imagePath);

    // 2. Auto-deskew
    final deskewedPath = await ImagePreprocessor.autoDeskew(enhancedPath, _engine);

    // 3. Recognize text
    final result = await _engine.recognizeText(deskewedPath);
    final rawText = result.fullText;

    // 4. Post-processing: substitute characters FIRST, then strip non-digits
    final cleanedDigits = OcrValidation.cleanMeterDigits(rawText);

    if (!OcrValidation.isValidMeterReading(cleanedDigits)) {
      return MeterOcrResult(
        reading: null,
        rawText: rawText,
        errorMessage: 'Không đọc được dãy số đồng hồ. Vui lòng chọn lại vùng số hoặc nhập thủ công.',
        processedImagePath: deskewedPath,
      );
    }

    final val = double.tryParse(cleanedDigits);
    if (val == null) {
      return MeterOcrResult(
        reading: null,
        rawText: rawText,
        errorMessage: 'Dãy số đọc được không hợp lệ.',
        processedImagePath: deskewedPath,
      );
    }

    return MeterOcrResult(
      reading: val,
      rawText: rawText,
      errorMessage: null,
      processedImagePath: deskewedPath,
    );
  }

  Future<void> dispose() => _engine.dispose();
}

