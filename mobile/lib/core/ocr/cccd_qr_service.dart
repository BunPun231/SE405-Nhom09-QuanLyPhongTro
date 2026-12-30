import 'dart:io';
import 'dart:convert';
import 'dart:ffi' as ffi;

import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv_dart.dart' as cv;
// ignore: implementation_imports
import 'package:dartcv4/src/g/contrib.g.dart' as ccontrib;

extension WeChatQRCodeUtf8Ext on cv.WeChatQRCode {
  (List<String>, cv.VecMat points) detectAndDecodeUtf8(cv.InputArray img, [cv.VecMat? points]) {
    points ??= cv.VecMat();
    final strs = cv.VecVecChar();
    cv.cvRun(
      () => ccontrib.cv_wechat_qrcode_WeChatQRCode_detectAndDecode(
        ref,
        img.ref,
        points!.ptr,
        strs.ptr,
        ffi.nullptr,
      ),
    );
    final list = <String>[];
    for (int i = 0; i < strs.length; i++) {
      final vecChar = strs[i];
      final bytes = vecChar.map((b) => b & 0xFF).toList();
      list.add(utf8.decode(bytes, allowMalformed: true));
      vecChar.dispose();
    }
    strs.dispose();
    return (list, points);
  }
}

/// Downscale a [cv.Mat] so its longest side is at most [maxSide], keeping the
/// aspect ratio. Returns [src] unchanged when it already fits; otherwise a new
/// resized Mat that the caller must dispose.
cv.Mat _downscaleForQr(cv.Mat src, {int maxSide = 1600}) {
  final longest = src.cols > src.rows ? src.cols : src.rows;
  if (longest <= maxSide) return src;
  final scale = maxSide / longest;
  final newW = (src.cols * scale).round();
  final newH = (src.rows * scale).round();
  return cv.resize(src, (newW, newH), interpolation: cv.INTER_AREA);
}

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
      final decoded = img.decodeImage(bytes);
      if (decoded != null) {
        final original = img.bakeOrientation(decoded);
        debugPrint('CCCD Image: ${original.width}x${original.height}');

        String? cropPath;
        String? red2xPath;

        if (original.width >= original.height) {
          final cropX = (original.width * 0.78).round();
          const cropY = 0;
          final cropW = (original.width * 0.22).round();
          final cropH = (original.height * 0.42).round();
          debugPrint('CCCD Crop (Horizontal): left=$cropX, top=$cropY, w=$cropW, h=$cropH');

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
          cropPath = '${imagePath}_qr_crop.png';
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
          red2xPath = '${imagePath}_qr_red2x.png';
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
        } else {
          debugPrint('CCCD Image: Dọc (${original.width}x${original.height}), bỏ qua Tầng 2 & 3 crop ngang, chuyển sang WeChatQRCode.');
        }

        // Tầng 4 & 5: WeChatQRCode via OpenCV
        cv.WeChatQRCode? detector;
        cv.Mat? cvCrop;
        cv.Mat? cvCropScaled;
        cv.Mat? cvOriginal;
        cv.Mat? cvOriginalScaled;
        cv.VecMat? pointsCrop;
        cv.VecMat? pointsOrig;
        try {
          debugPrint('CCCD QR: Thử WeChatQRCode detector...');
          detector = cv.WeChatQRCode.empty();

          // Tầng 4: Crop sát RGB (chỉ khi ảnh ngang có cropPath)
          if (cropPath != null) {
            cvCrop = cv.imread(cropPath);
            cvCropScaled = _downscaleForQr(cvCrop);
            pointsCrop = cv.VecMat();
            final resCrop = detector.detectAndDecodeUtf8(cvCropScaled, pointsCrop);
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
          }

          // Tầng 5: Ảnh gốc (downscale để tránh OOM với ảnh 24MP)
          cvOriginal = cv.imread(imagePath);
          cvOriginalScaled = _downscaleForQr(cvOriginal);
          debugPrint('CCCD QR (Tầng 5): Ảnh gốc ${cvOriginal.cols}x${cvOriginal.rows} -> ${cvOriginalScaled.cols}x${cvOriginalScaled.rows}');
          pointsOrig = cv.VecMat();
          final resOrig = detector.detectAndDecodeUtf8(cvOriginalScaled, pointsOrig);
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
          if (cvCropScaled != null && !identical(cvCropScaled, cvCrop)) cvCropScaled.dispose();
          cvCrop?.dispose();
          if (cvOriginalScaled != null && !identical(cvOriginalScaled, cvOriginal)) cvOriginalScaled.dispose();
          cvOriginal?.dispose();
          pointsCrop?.dispose();
          pointsOrig?.dispose();
        }

        await controller.dispose();
        debugPrint('CCCD QR: Không đọc được mã QR sau cả 5 tầng.');
        return CccdQrResult(rawData: '', debugCropPath: red2xPath ?? cropPath);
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
