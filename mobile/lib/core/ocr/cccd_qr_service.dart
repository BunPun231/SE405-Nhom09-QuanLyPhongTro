import 'package:zxing2/qrcode.dart' hide BarcodeFormat;
import 'dart:io';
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

      // Tầng 2: Crop góc trên bên phải, thử các biến thể gentler (1x và 2x, contrast 1.0 và 1.2, viền trắng 32px)
      debugPrint('CCCD QR (Tầng 2): Không tìm thấy ở tầng 1, thử crop góc trên bên phải với biến thể 1x và 2x gentler...');
      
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
        
        // Variant 1x
        final scaled1x = img.copyResize(resizedCorner, width: resizedCorner.width * 2, height: resizedCorner.height * 2);
        final gray1x = img.grayscale(scaled1x);
        final bordered1x = img.Image(width: gray1x.width + 64, height: gray1x.height + 64);
        img.fill(bordered1x, color: img.ColorRgb8(255, 255, 255));
        img.compositeImage(bordered1x, gray1x, dstX: 32, dstY: 32);

        final tempCornerPath = '${imagePath}_qr_corner.png';
        final tempFile = File(tempCornerPath);
        await tempFile.writeAsBytes(img.encodePng(bordered1x));

        // Variant 2x (contrast 1.2)
        final scaled2x = img.copyResize(resizedCorner, width: resizedCorner.width * 3, height: resizedCorner.height * 3);
        final gray2x = img.grayscale(scaled2x);
        final contrasted2x = img.adjustColor(gray2x, contrast: 1.2);
        final bordered2x = img.Image(width: contrasted2x.width + 64, height: contrasted2x.height + 64);
        img.fill(bordered2x, color: img.ColorRgb8(255, 255, 255));
        img.compositeImage(bordered2x, contrasted2x, dstX: 32, dstY: 32);


        final reader = QRCodeReader();

        // Helper function to decode zxing with binarizer
        String? tryZxing(img.Image imgSource, String variantName, bool useGlobalHist) {
          try {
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
            final binarizer = useGlobalHist 
                ? GlobalHistogramBinarizer(source) 
                : HybridBinarizer(source);
            final bitmap = BinaryBitmap(binarizer);
            final result = reader.decode(bitmap);
            if (result.text.isNotEmpty) {
              debugPrint('CCCD QR SUCCESS VIA ZXING2 [$variantName]: ${result.text}');
              return result.text;
            }
          } catch (e) {
            debugPrint('CCCD QR zxing2 [$variantName] failed: $e');
          }
          return null;
        }

        // Thử lần lượt các biến thể
        String? qrText = tryZxing(bordered1x, 'HybridBinarizer-1x', false);
        qrText ??= tryZxing(bordered1x, 'GlobalHistogramBinarizer-1x', true);
        qrText ??= tryZxing(bordered2x, 'HybridBinarizer-2x', false);
        qrText ??= tryZxing(bordered2x, 'GlobalHistogramBinarizer-2x', true);

        if (qrText != null) {
          return _parseQrData(qrText, debugCropPath: tempCornerPath);
        }
      }

      debugPrint('CCCD QR: Không đọc được mã QR trên CCCD. Vui lòng chụp rõ nét góc trên bên phải thẻ hoặc nhập thông tin thủ công.');
      return CccdQrResult(rawData: '', debugCropPath: '${imagePath}_qr_corner.png');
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
