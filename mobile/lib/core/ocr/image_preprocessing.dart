import 'dart:io';
import 'package:image/image.dart' as img;
import 'ocr_engine.dart';

class ImagePreprocessor {

  static Future<String> rotateImage(String imagePath, double angle) async {
    final bytes = await File(imagePath).readAsBytes();
    final original = img.decodeImage(bytes);
    if (original == null) return imagePath;

    final rotated = img.copyRotate(original, angle: angle);
    final rotPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_rot_${angle.toInt()}.jpg');
    final rotFile = File(rotPath);
    await rotFile.writeAsBytes(img.encodeJpg(rotated, quality: 90));
    return rotFile.path;
  }


  static Future<String> cropToRect(String imagePath, dynamic rect) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    final x = rect.left.toInt().clamp(0, decoded.width - 1);
    final y = rect.top.toInt().clamp(0, decoded.height - 1);
    final w = rect.width.toInt().clamp(1, decoded.width - x);
    final h = rect.height.toInt().clamp(1, decoded.height - y);

    final cropped = img.copyCrop(decoded, x: x, y: y, width: w, height: h);
    final outputPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_yolo_cropped.jpg');
    final outputFile = File(outputPath);
    await outputFile.writeAsBytes(img.encodeJpg(cropped, quality: 95));
    return outputFile.path;
  }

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

  /// Pipeline: Enlargement 2x (cubic) -> Grayscale & Dark Background Inversion -> Thresholding/Contrast (1.5) & Crop
  static Future<String> enhanceForMeter(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    // 1. Enlargement 2x (cubic interpolation)
    final resized = img.copyResize(
      decoded,
      width: decoded.width * 2,
      height: decoded.height * 2,
      interpolation: img.Interpolation.cubic,
    );

    // Crop wider strip for meter
    final width = resized.width;
    final height = resized.height;
    final cropWidth = (width * 0.90).round();
    final cropHeight = (height * 0.60).round().clamp(1, height);
    final cropX = ((width - cropWidth) / 2).round().clamp(0, width - 1);
    final cropY = ((height - cropHeight) / 2).round().clamp(0, height - 1);

    final cropped = img.copyCrop(
      resized,
      x: cropX,
      y: cropY,
      width: cropWidth,
      height: cropHeight,
    );

    // 2. Grayscale & Dark Background Detection (< 128) -> Invert if dark
    final gray = img.grayscale(cropped);
    double totalLuminance = 0;
    int pixelCount = 0;
    for (int y = 0; y < gray.height; y += 2) {
      for (int x = 0; x < gray.width; x += 2) {
        totalLuminance += gray.getPixel(x, y).r; // R equals G equals B in grayscale
        pixelCount++;
      }
    }
    final avgLuminance = pixelCount > 0 ? totalLuminance / pixelCount : 128.0;

    img.Image processed = gray;
    if (avgLuminance < 128) {
      // Dark background (e.g. electricity meter with white text) -> invert to black text on white bg
      processed = img.invert(gray);
    }

    // 3. Thresholding / Contrast (1.5)
    final enhanced = img.adjustColor(processed, contrast: 1.5);

    final outputPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_meter_enhanced.jpg');
    final outputFile = File(outputPath.endsWith('_meter_enhanced.jpg') ? outputPath : '${imagePath}_meter.jpg');
    await outputFile.writeAsBytes(img.encodeJpg(enhanced, quality: 90));
    return outputFile.path;
  }

  /// Pipeline without cropping: Adaptive enlargement -> Grayscale & Invert if dark -> Contrast 1.5
  static Future<String> enhanceForMeterNoCrop(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    // 1. Adaptive enlargement: if height < 150px -> height ~200px, else 2x
    final targetHeight = decoded.height < 150 ? 200 : decoded.height * 2;
    final scale = targetHeight / decoded.height;
    final resized = img.copyResize(
      decoded,
      width: (decoded.width * scale).round(),
      height: targetHeight,
      interpolation: img.Interpolation.cubic,
    );

    // 2. Grayscale & Dark Background Detection (< 128) -> Invert if dark
    final gray = img.grayscale(resized);
    double totalLuminance = 0;
    int pixelCount = 0;
    for (int y = 0; y < gray.height; y += 2) {
      for (int x = 0; x < gray.width; x += 2) {
        totalLuminance += gray.getPixel(x, y).r;
        pixelCount++;
      }
    }
    final avgLuminance = pixelCount > 0 ? totalLuminance / pixelCount : 128.0;

    img.Image processed = gray;
    if (avgLuminance < 128) {
      processed = img.invert(gray);
    } else {
      // Light background (water meter): increase contrast strongly to sharpen dim digits
      processed = img.adjustColor(gray, contrast: 1.8);
    }

    // 3. Thresholding / Contrast
    final enhanced = img.adjustColor(processed, contrast: 1.8);

    final outputPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_meter_nocrop.jpg');
    final outputFile = File(outputPath.endsWith('_meter_nocrop.jpg') ? outputPath : '${imagePath}_meter_nocrop.jpg');
    await outputFile.writeAsBytes(img.encodeJpg(enhanced, quality: 90));
    return outputFile.path;
  }

  static Future<String> adjustContrast(String imagePath, double contrast) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return imagePath;

    final enhanced = img.adjustColor(decoded, contrast: contrast);
    final outPath = imagePath.replaceAll(RegExp(r'\.(jpg|png|jpeg)$', caseSensitive: false), '_contrast.jpg');
    final outFile = File(outPath);
    await outFile.writeAsBytes(img.encodeJpg(enhanced, quality: 90));
    return outFile.path;
  }
}