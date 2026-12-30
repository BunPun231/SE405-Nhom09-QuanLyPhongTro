import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv_dart.dart' as cv;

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
  Future<void> dispose() async {}

  Future<CccdQrResult> extractFromIdCard(String imagePath) async {
    final controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);

    try {
      // Tầng 1: Analyze original image
      final capture1 = await controller.analyzeImage(imagePath);
      if (capture1 != null && capture1.barcodes.isNotEmpty) {
        final rawValue = capture1.barcodes.first.rawValue;
        if (rawValue != null && rawValue.isNotEmpty) {
          debugPrint('CCCD QR SUCCESS VIA MOBILE_SCANNER [Tầng 1]: $rawValue');
          await controller.dispose();
          return _parseQrData(rawValue);
        }
      }
      debugPrint('CCCD QR (Tầng 1): Không tìm thấy mã QR trên ảnh gốc.');

      final bytes = await File(imagePath).readAsBytes();
      final original = img.decodeImage(bytes);
      if (original != null) {
        debugPrint('CCCD Image: ${original.width}x${original.height}');
        final cropX = (original.width * 0.78).round();
        const cropY = 0;
        final cropW = (original.width * 0.22).round();
        final cropH = (original.height * 0.42).round();
        debugPrint('CCCD Crop: left=$cropX, top=$cropY, w=$cropW, h=$cropH');

        final qrCorner = img.copyCrop(original, x: cropX, y: cropY, width: cropW, height: cropH);

        // Limit width max 1200px
        final effectiveCropW = qrCorner.width > 1200 ? 1200 : qrCorner.width;
        final effectiveCropH = (effectiveCropW / qrCorner.width * qrCorner.height).round();
        final resizedCorner = effectiveCropW < qrCorner.width 
            ? img.copyResize(qrCorner, width: effectiveCropW, height: effectiveCropH)
            : qrCorner;

        // Helper to add 32px white border (quiet zone)
        img.Image addBorder(img.Image src) {
          final bordered = img.Image(width: src.width + 64, height: src.height + 64);
          img.fill(bordered, color: img.ColorRgb8(255, 255, 255));
          img.compositeImage(bordered, src, dstX: 32, dstY: 32);
          return bordered;
        }

        // Tầng 2: Cropped RGB corner with 32px white border
        final borderedCrop = addBorder(resizedCorner);
        final cropPath = '${imagePath}_qr_crop.png';
        await File(cropPath).writeAsBytes(img.encodePng(borderedCrop));

        final capture2 = await controller.analyzeImage(cropPath);
        if (capture2 != null && capture2.barcodes.isNotEmpty) {
          final rawValue = capture2.barcodes.first.rawValue;
          if (rawValue != null && rawValue.isNotEmpty) {
            debugPrint('CCCD QR SUCCESS VIA MOBILE_SCANNER [Tầng 2]: $rawValue');
            await controller.dispose();
            return _parseQrData(rawValue);
          }
        }
        debugPrint('CCCD QR (Tầng 2): Không tìm thấy mã QR trên ảnh crop RGB.');

        // Tầng 3: Red channel 2x (Interpolation.cubic, no hard threshold)
        final red1x = img.Image(width: resizedCorner.width, height: resizedCorner.height);
        for (int y = 0; y < resizedCorner.height; y++) {
          for (int x = 0; x < resizedCorner.width; x++) {
            final pixel = resizedCorner.getPixel(x, y);
            final red = pixel.r.toInt();
            red1x.setPixelRgba(x, y, red, red, red, 255);
          }
        }

        final red2x = img.copyResize(
          red1x, 
          width: red1x.width * 2, 
          height: red1x.height * 2, 
          interpolation: img.Interpolation.cubic
        );

        final borderedRed2x = addBorder(red2x);
        final red2xPath = '${imagePath}_qr_red2x.png';
        await File(red2xPath).writeAsBytes(img.encodePng(borderedRed2x));

        final capture3 = await controller.analyzeImage(red2xPath);
        if (capture3 != null && capture3.barcodes.isNotEmpty) {
          final rawValue = capture3.barcodes.first.rawValue;
          if (rawValue != null && rawValue.isNotEmpty) {
            debugPrint('CCCD QR SUCCESS VIA MOBILE_SCANNER [Tầng 3]: $rawValue');
            await controller.dispose();
            return _parseQrData(rawValue);
          }
        }
        debugPrint('CCCD QR (Tầng 3): Không tìm thấy mã QR trên Red channel 2x.');

        // Tầng 4 & 5: WeChatQRCode via OpenCV
        cv.WeChatQRCode? detector;
        cv.Mat? cvCrop;
        cv.Mat? cvOriginal;
        cv.VecMat? pointsCrop;
        cv.VecMat? pointsOrig;
        try {
          debugPrint('CCCD QR: Thử WeChatQRCode detector...');
          detector = cv.WeChatQRCode.empty();

          // Tầng 4: Crop sát RGB
          cvCrop = cv.imread(cropPath);
          pointsCrop = cv.VecMat();
          final resCrop = detector.detectAndDecode(cvCrop, pointsCrop);
          if (resCrop.$1.isNotEmpty && resCrop.$1.first.isNotEmpty) {
            final qrText = resCrop.$1.first;
            debugPrint('CCCD QR SUCCESS VIA WECHAT_QRCODE [Tầng 4 - crop]: $qrText');
            pointsCrop.dispose();
            await controller.dispose();
            return _parseQrData(qrText, debugCropPath: cropPath);
          }
          pointsCrop.dispose();
          pointsCrop = null;
          debugPrint('CCCD QR (Tầng 4): WeChatQRCode không tìm thấy mã QR trên crop.');

          // Tầng 5: Ảnh gốc
          cvOriginal = cv.imread(imagePath);
          pointsOrig = cv.VecMat();
          final resOrig = detector.detectAndDecode(cvOriginal, pointsOrig);
          if (resOrig.$1.isNotEmpty && resOrig.$1.first.isNotEmpty) {
            final qrText = resOrig.$1.first;
            debugPrint('CCCD QR SUCCESS VIA WECHAT_QRCODE [Tầng 5 - gốc]: $qrText');
            pointsOrig.dispose();
            await controller.dispose();
            return _parseQrData(qrText, debugCropPath: cropPath);
          }
          pointsOrig.dispose();
          pointsOrig = null;
          debugPrint('CCCD QR (Tầng 5): WeChatQRCode không tìm thấy mã QR trên ảnh gốc.');
        } catch (e) {
          debugPrint('CCCD QR WeChatQRCode Error: $e');
        } finally {
          detector?.dispose();
          cvCrop?.dispose();
          cvOriginal?.dispose();
          pointsCrop?.dispose();
          pointsOrig?.dispose();
        }

        await controller.dispose();
        debugPrint('CCCD QR: Không đọc được mã QR sau cả 5 tầng.');
        return CccdQrResult(rawData: '', debugCropPath: red2xPath);
      }

      await controller.dispose();
      debugPrint('CCCD QR: Không đọc được mã QR trên CCCD. Vui lòng chụp rõ nét góc trên bên phải thẻ hoặc nhập thông tin thủ công.');
      return CccdQrResult(rawData: '', debugCropPath: null);
    } catch (e) {
      await controller.dispose();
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

  DateTime? _parseDateFlexible(String dateStr) {
    if (dateStr.length == 8) {
      final day = int.tryParse(dateStr.substring(0, 2));
      final month = int.tryParse(dateStr.substring(2, 4));
      final year = int.tryParse(dateStr.substring(4, 8));
      if (day != null && month != null && year != null) {
        return DateTime(year, month, day);
      }
    }
    return null;
  }
}
