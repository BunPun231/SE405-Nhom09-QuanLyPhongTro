import 'package:zxing2/qrcode.dart' hide BarcodeFormat;
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image/image.dart' as img;

class CccdQrResult {
  final String? idNumber;
  final String? oldIdNumber;
  final String? fullName;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? address;
  final DateTime? issueDate;
  final String rawData;
  final String? debugCropPath;

  CccdQrResult({
    this.idNumber,
    this.oldIdNumber,
    this.fullName,
    this.dateOfBirth,
    this.gender,
    this.address,
    this.issueDate,
    required this.rawData,
    this.debugCropPath,
  });
}

class CccdQrService {
  final BarcodeScanner _scanner = BarcodeScanner(formats: [BarcodeFormat.qrCode, BarcodeFormat.all]);

    Future<CccdQrResult> extractFromIdCard(String imagePath) async {
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      List<Barcode> barcodes = await _scanner.processImage(inputImage);

      debugPrint('CCCD QR COUNT (Tầng 1): ${barcodes.length}');

      if (barcodes.isNotEmpty) {
        final rawValue = barcodes.first.rawValue;
        if (rawValue != null && rawValue.isNotEmpty) {
          debugPrint('CCCD QR RAW (Tầng 1): $rawValue');
          return _parseQrData(rawValue);
        }
      }

      // Tầng 2: Crop góc trên bên phải, thử Red channel tự nhiên (1x, 2x) trước, sau đó threshold smudge-safe (85, 100, 175, 190) trên 2x
      debugPrint('CCCD QR (Tầng 2): Không tìm thấy ở tầng 1, thử Red channel tự nhiên và smudge-safe thresholds...');
      
      final bytes = await File(imagePath).readAsBytes();
      final original = img.decodeImage(bytes);
      if (original != null) {
        debugPrint('CCCD Image: ${original.width}x${original.height}');
        final cropX = (original.width * 0.70).round();
        const cropY = 0;
        final cropW = (original.width * 0.30).round();
        final cropH = (original.height * 0.40).round();
        debugPrint('CCCD Crop: left=$cropX, top=$cropY, w=$cropW, h=$cropH');
        
        final qrCorner = img.copyCrop(original, x: cropX, y: cropY, width: cropW, height: cropH);
        
        // Limit width max 1200px
        final effectiveCropW = qrCorner.width > 1200 ? 1200 : qrCorner.width;
        final effectiveCropH = (effectiveCropW / qrCorner.width * qrCorner.height).round();
        final resizedCorner = effectiveCropW < qrCorner.width 
            ? img.copyResize(qrCorner, width: effectiveCropW, height: effectiveCropH)
            : qrCorner;
        
        // 1. Extract Red channel 1x (natural grayscale)
        final red1x = img.Image(width: resizedCorner.width, height: resizedCorner.height);
        for (int y = 0; y < resizedCorner.height; y++) {
          for (int x = 0; x < resizedCorner.width; x++) {
            final pixel = resizedCorner.getPixel(x, y);
            final red = pixel.r.toInt();
            red1x.setPixelRgba(x, y, red, red, red, 255);
          }
        }

        // 2. Extract Red channel 2x (upscale cubic)
        final red2x = img.copyResize(
          red1x, 
          width: red1x.width * 2, 
          height: red1x.height * 2, 
          interpolation: img.Interpolation.cubic
        );

        // Helper to add 32px white border
        img.Image addBorder(img.Image src) {
          final bordered = img.Image(width: src.width + 64, height: src.height + 64);
          img.fill(bordered, color: img.ColorRgb8(255, 255, 255));
          img.compositeImage(bordered, src, dstX: 32, dstY: 32);
          return bordered;
        }

        // Build variants map (ordered)
        final variants = <String, img.Image>{
          'Red-1x': addBorder(red1x),
          'Red-2x': addBorder(red2x),
        };

        // Add smudge-safe threshold variants on red2x
        final smudgeThresholds = [85, 100, 175, 190];
        for (final thresh in smudgeThresholds) {
          final binary = img.Image(width: red2x.width, height: red2x.height);
          for (int y = 0; y < red2x.height; y++) {
            for (int x = 0; x < red2x.width; x++) {
              final gray = red2x.getPixel(x, y).r.toInt();
              final binaryVal = gray < thresh ? 0 : 255;
              binary.setPixelRgba(x, y, binaryVal, binaryVal, binaryVal, 255);
            }
          }
          variants['Red-2x-Thresh$thresh'] = addBorder(binary);
        }

        final reader = QRCodeReader();
        String? qrText;
        String? successVariant;

        // Try decode each variant with Hybrid and Global binarizers
        for (final entry in variants.entries) {
          final variantName = entry.key;
          final imgSource = entry.value;

          final width = imgSource.width;
          final height = imgSource.height;
          final luminances = Int32List(width * height);
          for (int y = 0; y < height; y++) {
            for (int x = 0; x < width; x++) {
              final pixel = imgSource.getPixel(x, y);
              luminances[y * width + x] = pixel.r.toInt();
            }
          }
          final source = RGBLuminanceSource(width, height, luminances);

          // Try HybridBinarizer
          try {
            final binarizer = HybridBinarizer(source);
            final bitmap = BinaryBitmap(binarizer);
            final result = reader.decode(bitmap);
            if (result.text.isNotEmpty) {
              qrText = result.text;
              successVariant = '$variantName/Hybrid';
              debugPrint('CCCD QR SUCCESS VIA ZXING2 [$successVariant]: ${qrText.substring(0, min(50, qrText.length))}...');
              break;
            }
          } catch (e) {
            debugPrint('CCCD QR zxing2 [$variantName/Hybrid] failed: $e');
          }

          // Try GlobalHistogramBinarizer
          try {
            final binarizer = GlobalHistogramBinarizer(source);
            final bitmap = BinaryBitmap(binarizer);
            final result = reader.decode(bitmap);
            if (result.text.isNotEmpty) {
              qrText = result.text;
              successVariant = '$variantName/Global';
              debugPrint('CCCD QR SUCCESS VIA ZXING2 [$successVariant]: ${qrText.substring(0, min(50, qrText.length))}...');
              break;
            }
          } catch (e) {
            debugPrint('CCCD QR zxing2 [$variantName/Global] failed: $e');
          }
        }

        if (qrText != null) {
          return _parseQrData(qrText, debugCropPath: null);
        }

        // All failed → write Red-2x (natural grayscale) to disk for debug preview
        final red2xImage = variants['Red-2x']!;
        final debugPath = '${imagePath}_qr_red2x.png';
        await File(debugPath).writeAsBytes(img.encodePng(red2xImage));

        debugPrint('CCCD QR: Không đọc được mã QR sau khi thử Red channel (1x, 2x) và smudge-safe thresholds (85/100/175/190).');
        return CccdQrResult(rawData: '', debugCropPath: debugPath);
      }

      debugPrint('CCCD QR: Không đọc được mã QR trên CCCD. Vui lòng chụp rõ nét góc trên bên phải thẻ hoặc nhập thông tin thủ công.');
      return CccdQrResult(rawData: '', debugCropPath: null);
    } catch (e) {
      debugPrint('CCCD QR Error: $e');
      return CccdQrResult(rawData: '', debugCropPath: null);
    }
  }

  CccdQrResult _parseQrData(String rawData, {String? debugCropPath}) {
    final parts = rawData.split('|');
    if (parts.length < 6) return CccdQrResult(rawData: rawData, debugCropPath: debugCropPath);

    final idNumber = parts[0].trim();
    final oldIdNumber = parts.length > 1 ? parts[1].trim() : null;
    final fullName = parts.length > 2 ? parts[2].trim() : null;

    DateTime? dob;
    if (parts.length > 3) {
      dob = _parseDateFlexible(parts[3].trim());
    }

    final gender = parts.length > 4 ? parts[4].trim() : null;
    final address = parts.length > 5 ? parts[5].trim() : null;

    DateTime? issueDate;
    if (parts.length > 6) {
      issueDate = _parseDateFlexible(parts[6].trim());
    }

    return CccdQrResult(
      idNumber: idNumber.isNotEmpty ? idNumber : null,
      oldIdNumber: oldIdNumber?.isNotEmpty == true ? oldIdNumber : null,
      fullName: fullName?.isNotEmpty == true ? fullName : null,
      dateOfBirth: dob,
      gender: gender?.isNotEmpty == true ? gender : null,
      address: address?.isNotEmpty == true ? address : null,
      issueDate: issueDate,
      rawData: rawData,
      debugCropPath: debugCropPath,
    );
  }

  DateTime? _parseDateFlexible(String raw) {
    try {
      if (raw.contains('/')) {
        final p = raw.split('/');
        if (p.length == 3) {
          return DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
        }
      } else if (raw.length == 8) {
        return DateTime(
          int.parse(raw.substring(4, 8)),
          int.parse(raw.substring(2, 4)),
          int.parse(raw.substring(0, 2)),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> dispose() async {
    await _scanner.close();
  }
}
