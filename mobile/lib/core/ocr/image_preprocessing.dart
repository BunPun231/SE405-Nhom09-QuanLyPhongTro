import 'dart:io';
import 'package:image/image.dart' as img;
import 'ocr_engine.dart';

class ImagePreprocessor {
  /// Check line angles from initial OCR scan; if avg angle > 2.0 degrees, rotate image back
  static Future<String> autoDeskew(String imagePath, OcrEngine engine) async {
    final firstScan = await engine.recognizeText(imagePath);
    if (firstScan.lines.isEmpty) return imagePath;

    double totalAngle = 0;
    int totalLength = 0;

    for (final line in firstScan.lines) {
      final length = line.text.trim().length;
      if (length > 0) {
        totalAngle += line.angle * length;
        totalLength += length;
      }
    }

    if (totalLength == 0) return imagePath;
    final avgAngle = totalAngle / totalLength;

    if (avgAngle.abs() <= 2.0) {
      return imagePath;
    }

    final bytes = await File(imagePath).readAsBytes();
    final original = img.decodeImage(bytes);
    if (original == null) return imagePath;

    // image v4.1.7 named parameter: copyRotate(image, angle: deg)
    final rotated = img.copyRotate(original, angle: -avgAngle);

    final deskewedPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_deskewed.jpg');
    final deskewedFile = File(deskewedPath.endsWith('_deskewed.jpg') ? deskewedPath : '${imagePath}_deskewed.jpg');
    await deskewedFile.writeAsBytes(img.encodeJpg(rotated, quality: 90));

    return deskewedFile.path;
  }

  /// Enhance image for CCCD (contrast ~1.15)
  static Future<String> enhanceForCccd(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    final enhanced = img.adjustColor(decoded, contrast: 1.15);
    final outputPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_cccd_enhanced.jpg');
    final outputFile = File(outputPath.endsWith('_cccd_enhanced.jpg') ? outputPath : '${imagePath}_enhanced.jpg');
    await outputFile.writeAsBytes(img.encodeJpg(enhanced, quality: 92));
    return outputFile.path;
  }

  /// Enhance & crop center 4:1 strip for meter (keep color, contrast 1.0 - no grayscale)
  static Future<String> enhanceForMeter(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    // Giữ nguyên màu sắc, contrast = 1.0 (không chuyển xám vì số đỏ trên nền trắng)
    final enhanced = img.adjustColor(decoded, contrast: 1.0);

    // Auto-crop center 4:1 aspect ratio strip
    final width = enhanced.width;
    final height = enhanced.height;
    final cropWidth = (width * 0.85).round();
    final cropHeight = (cropWidth / 4.0).round().clamp(1, height);
    final cropX = ((width - cropWidth) / 2).round().clamp(0, width - 1);
    final cropY = ((height - cropHeight) / 2).round().clamp(0, height - 1);

    final cropped = img.copyCrop(
      enhanced,
      x: cropX,
      y: cropY,
      width: cropWidth,
      height: cropHeight,
    );

    final outputPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_meter_enhanced.jpg');
    final outputFile = File(outputPath.endsWith('_meter_enhanced.jpg') ? outputPath : '${imagePath}_meter.jpg');
    await outputFile.writeAsBytes(img.encodeJpg(cropped, quality: 90));
    return outputFile.path;
  }

  /// Enhance without cropping (keep color, contrast 1.0) — dùng khi user đã tự crop vùng số bằng ImageCropper.
  static Future<String> enhanceForMeterNoCrop(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    final enhanced = img.adjustColor(decoded, contrast: 1.0);

    final outputPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_meter_nocrop.jpg');
    final outputFile = File(outputPath.endsWith('_meter_nocrop.jpg') ? outputPath : '${imagePath}_meter_nocrop.jpg');
    await outputFile.writeAsBytes(img.encodeJpg(enhanced, quality: 90));
    return outputFile.path;
  }
}
