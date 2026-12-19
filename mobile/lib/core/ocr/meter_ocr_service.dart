import 'package:flutter/foundation.dart';
import 'mlkit_ocr_engine.dart';
import 'ocr_engine.dart';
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
  final OcrEngine _engine;

  MeterOcrService({OcrEngine? engine}) : _engine = engine ?? MlKitOcrEngine();

  Future<MeterOcrResult> extractReading(String imagePath) =>
      _extract(imagePath, autoCrop: true);

  Future<MeterOcrResult> extractFromCroppedRegion(String croppedPath) =>
      _extract(croppedPath, autoCrop: false);

  Future<MeterOcrResult> _extract(String imagePath, {required bool autoCrop}) async {
    debugPrint('METER INPUT PATH:  (autoCrop: )');

    final enhancedPath = autoCrop
        ? await ImagePreprocessor.enhanceForMeter(imagePath)
        : await ImagePreprocessor.enhanceForMeterNoCrop(imagePath);

    final deskewedPath = await ImagePreprocessor.autoDeskew(enhancedPath, _engine);

    final result = await _engine.recognizeText(deskewedPath);
    final rawText = result.fullText;
    debugPrint('METER RAW OCR: ');

    String? bestCandidate;
    for (final line in result.lines) {
      final lineText = line.text.trim();
      if (lineText.isEmpty) continue;
      if (OcrValidation.isTechnicalLine(lineText)) {
        debugPrint('METER SKIP TECH LINE: ');
        continue;
      }

      final cleaned = OcrValidation.cleanMeterDigits(lineText);
      debugPrint('METER LINE: "" -> CLEANED: ""');
      if (OcrValidation.isValidMeterReading(cleaned)) {
        bestCandidate = cleaned;
        break;
      }
    }

    if (bestCandidate == null) {
      final nonTechLines = result.lines
          .map((l) => l.text.trim())
          .where((t) => t.isNotEmpty && !OcrValidation.isTechnicalLine(t))
          .join(' ');
      final fallbackCleaned = OcrValidation.cleanMeterDigits(nonTechLines);
      if (OcrValidation.isValidMeterReading(fallbackCleaned)) {
        bestCandidate = fallbackCleaned;
      }
    }

    debugPrint('METER BEST CANDIDATE: ');

    if (bestCandidate == null || !OcrValidation.isValidMeterReading(bestCandidate)) {
      return MeterOcrResult(
        reading: null,
        rawText: rawText,
        errorMessage: 'Không đọc được dãy số đồng hồ. Vui lòng chọn lại vùng số hoặc nhập thủ công.',
        processedImagePath: deskewedPath,
      );
    }

    final val = double.tryParse(bestCandidate);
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