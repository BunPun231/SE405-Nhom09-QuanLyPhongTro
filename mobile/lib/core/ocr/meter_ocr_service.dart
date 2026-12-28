
import 'package:flutter/foundation.dart';
import 'image_preprocessing.dart';
import 'mlkit_ocr_engine.dart';
import 'ocr_engine.dart';
import 'ocr_validation.dart';
import 'meter_yolo_detector.dart';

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
  final MeterYoloDetector _yoloDetector = MeterYoloDetector();

  MeterOcrService({OcrEngine? engine}) : _engine = engine ?? MlKitOcrEngine();

  Future<MeterOcrResult> extractReading(String imagePath) async {
    debugPrint('METER INPUT PATH: $imagePath');

    // Bước 1: Chạy YOLO detector trên ảnh gốc
    final yoloResult = await _yoloDetector.detect(imagePath);
    debugPrint('YOLO DETECTED: border=${yoloResult.borderRect}, isVertical=${yoloResult.isVertical}, digits=${yoloResult.digitsText}, conf=${yoloResult.confidence}');

    // Nếu YOLO tìm thấy digitsText hợp lệ (4-7 chữ số) và confidence >= 0.85, ưu tiên dùng luôn
    if (yoloResult.confidence >= 0.85 && OcrValidation.isValidMeterReading(yoloResult.digitsText)) {
      final val = double.tryParse(yoloResult.digitsText);
      if (val != null && yoloResult.borderRect != null) {
        final croppedPath = await ImagePreprocessor.cropToRect(imagePath, yoloResult.borderRect!);
        debugPrint('METER SUCCESS VIA YOLO DIRECT: $val (conf=${yoloResult.confidence})');
        return MeterOcrResult(
          reading: val,
          rawText: yoloResult.digitsText,
          errorMessage: null,
          processedImagePath: croppedPath,
        );
      }
    }

    MeterOcrResult result;
    // Bước 2 & 3: Nếu có borderRect từ YOLO, bỏ qua auto-crop thừa, áp dụng chiến lược xoay 2 bước dựa vào isVertical
    if (yoloResult.borderRect != null) {
      final croppedPath = await ImagePreprocessor.cropToRect(imagePath, yoloResult.borderRect!);
      result = await _extractWithRotationStrategy(croppedPath, yoloResult.isVertical);
    } else {
      // Fallback cuối: Nếu không có borderRect từ YOLO, rơi về luồng cũ (ImageCropper + ML Kit)
      final enhancedPath = await ImagePreprocessor.enhanceForMeter(imagePath);
      result = await _extractClassic(enhancedPath);
    }

    // Nếu OCR fail hoàn toàn nhưng YOLO có đọc được digits với conf >= 0.50 và length 4-6, fallback về YOLO
    if (result.reading == null && 
        yoloResult.digitsText.isNotEmpty && 
        yoloResult.digitsText.length >= 4 && 
        yoloResult.digitsText.length <= 6 && 
        yoloResult.confidence >= 0.50) {
      final val = double.tryParse(yoloResult.digitsText);
      if (val != null) {
        debugPrint('METER FALLBACK TO YOLO (conf=${yoloResult.confidence}): $val');
        return MeterOcrResult(
          reading: val,
          rawText: 'YOLO_FALLBACK: ${yoloResult.digitsText}',
          errorMessage: null,
          processedImagePath: result.processedImagePath,
        );
      }
    }

    return result;
  }

  Future<MeterOcrResult> extractFromCroppedRegion(String croppedPath) async {
    return await _extractWithRotationStrategy(croppedPath, false);
  }

  Future<MeterOcrResult> _extractWithRotationStrategy(String imagePath, bool isVertical) async {
    final rotations = isVertical ? [90.0, 270.0] : [0.0, 180.0];
    String? bestCandidate;
    String bestRawText = '';
    String bestImagePath = imagePath;

    for (final angle in rotations) {
      String testPath = imagePath;
      if (angle != 0.0) {
        testPath = await ImagePreprocessor.rotateImage(imagePath, angle);
      }

      // Tiền xử lý chuẩn (Enlargement 2x + Grayscale + Auto-Invert nếu nền tối + Contrast 1.5)
      final processedPath = await ImagePreprocessor.enhanceForMeterNoCrop(testPath);
      final deskewedPath = await ImagePreprocessor.autoDeskew(processedPath, _engine);

      final result = await _engine.recognizeText(deskewedPath);
      debugPrint('METER OCR (angle $angle): ${result.fullText}');

      final candidate = _pickBestCandidate(result.lines);
      if (candidate != null && OcrValidation.isValidMeterReading(candidate)) {
        bestCandidate = candidate;
        bestRawText = result.fullText;
        bestImagePath = deskewedPath;
        break;
      }
    }

    if (bestCandidate != null) {
      return _buildResult(bestCandidate, bestRawText, bestImagePath);
    }

    final fallbackPath = await ImagePreprocessor.adjustContrast(imagePath, 1.8);
    final fallbackResult = await _engine.recognizeText(fallbackPath);
    final fallbackCandidate = _pickBestCandidate(fallbackResult.lines);

    if (fallbackCandidate != null) {
      return _buildResult(fallbackCandidate, fallbackResult.fullText, fallbackPath);
    }

    return MeterOcrResult(
      reading: null,
      rawText: bestRawText,
      errorMessage: 'Không đọc được dãy số đồng hồ. Vui lòng chọn lại vùng số hoặc nhập thủ công.',
      processedImagePath: bestImagePath,
    );
  }

  Future<MeterOcrResult> _extractClassic(String enhancedPath) async {
    final deskewedPath = await ImagePreprocessor.autoDeskew(enhancedPath, _engine);
    final result = await _engine.recognizeText(deskewedPath);
    final candidate = _pickBestCandidate(result.lines);

    if (candidate != null) {
      return _buildResult(candidate, result.fullText, deskewedPath);
    }

    return MeterOcrResult(
      reading: null,
      rawText: result.fullText,
      errorMessage: 'Không đọc được dãy số đồng hồ. Vui lòng chọn lại vùng số hoặc nhập thủ công.',
      processedImagePath: deskewedPath,
    );
  }

  String? _pickBestCandidate(List<OcrTextLine> lines) {
    String? bestCandidate;
    double maxBoundingHeight = -1.0;

    for (final line in lines) {
      final lineText = line.text.trim();
      final boxHeight = line.boundingBox.height;

      if (lineText.isEmpty) continue;
      if (OcrValidation.isTechnicalLine(lineText)) continue;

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

  Future<void> dispose() async {
    await _yoloDetector.dispose();
    await _engine.dispose();
  }
}
