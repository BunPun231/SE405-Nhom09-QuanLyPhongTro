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
    debugPrint('METER INPUT PATH: $imagePath (autoCrop: $autoCrop)');

    final enhancedPath = autoCrop
        ? await ImagePreprocessor.enhanceForMeter(imagePath)
        : await ImagePreprocessor.enhanceForMeterNoCrop(imagePath);

    final deskewedPath = await ImagePreprocessor.autoDeskew(enhancedPath, _engine);

    // Lượt 1: OCR trên ảnh đã tiền xử lý & deskew
    final result = await _engine.recognizeText(deskewedPath);
    final rawText = result.fullText;
    debugPrint('METER RAW OCR (pass 1): $rawText');
    final candidate = _pickBestCandidate(result.lines);
    if (candidate != null) {
      return _buildResult(candidate, rawText, deskewedPath);
    }

    // Fallback: tăng contrast thêm nếu lượt đầu chưa ra kết quả
    debugPrint('METER FALLBACK: tăng contrast 1.5 và quét lại');
    final contrastPath = await ImagePreprocessor.adjustContrast(deskewedPath, 1.5);
    final contrastResult = await _engine.recognizeText(contrastPath);
    debugPrint('METER RAW OCR (contrast 1.5): ${contrastResult.fullText}');
    final contrastCandidate = _pickBestCandidate(contrastResult.lines);
    if (contrastCandidate != null) {
      return _buildResult(contrastCandidate, contrastResult.fullText, contrastPath);
    }

    return MeterOcrResult(
      reading: null,
      rawText: rawText,
      errorMessage: 'Không đọc được dãy số đồng hồ. Vui lòng chọn lại vùng số hoặc nhập thủ công.',
      processedImagePath: deskewedPath,
    );
  }

  /// Duyệt từng dòng, bỏ dòng rác, chọn dòng có boundingBox.height lớn nhất trong số dòng hợp lệ.
  String? _pickBestCandidate(List<OcrTextLine> lines) {
    String? bestCandidate;
    double maxBoundingHeight = -1.0;

    for (final line in lines) {
      final lineText = line.text.trim();
      final boxHeight = line.boundingBox.height;
      debugPrint('METER LINE: "$lineText" (height: $boxHeight)');

      if (lineText.isEmpty) continue;
      if (OcrValidation.isTechnicalLine(lineText)) {
        debugPrint('METER SKIP TECH LINE: $lineText');
        continue;
      }

      final cleaned = OcrValidation.cleanMeterDigits(lineText);
      if (OcrValidation.isValidMeterReading(cleaned) && boxHeight > maxBoundingHeight) {
        maxBoundingHeight = boxHeight;
        bestCandidate = cleaned;
      }
    }

    if (bestCandidate == null) {
      final nonTechLines = lines
          .map((l) => l.text.trim())
          .where((t) => t.isNotEmpty && !OcrValidation.isTechnicalLine(t))
          .join(' ');
      final fallbackCleaned = OcrValidation.cleanMeterDigits(nonTechLines);
      if (OcrValidation.isValidMeterReading(fallbackCleaned)) {
        bestCandidate = fallbackCleaned;
      }
    }

    debugPrint('METER SELECTED CANDIDATE: $bestCandidate (maxHeight: $maxBoundingHeight)');
    return bestCandidate;
  }

  MeterOcrResult _buildResult(String candidate, String rawText, String processedPath) {
    final val = double.tryParse(candidate);
    if (val == null) {
      return MeterOcrResult(
        reading: null,
        rawText: rawText,
        errorMessage: 'Dãy số đọc được không hợp lệ.',
        processedImagePath: processedPath,
      );
    }
    return MeterOcrResult(
      reading: val,
      rawText: rawText,
      errorMessage: null,
      processedImagePath: processedPath,
    );
  }

  Future<void> dispose() => _engine.dispose();
}