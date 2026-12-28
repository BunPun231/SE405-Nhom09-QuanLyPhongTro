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

  CccdQrResult({
    this.idNumber,
    this.oldIdNumber,
    this.fullName,
    this.dateOfBirth,
    this.gender,
    this.address,
    this.issueDate,
    required this.rawData,
  });
}

class CccdQrService {
  final BarcodeScanner _scanner = BarcodeScanner(formats: [BarcodeFormat.qrCode, BarcodeFormat.all]);

  Future<CccdQrResult?> extractFromIdCard(String imagePath) async {
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      List<Barcode> barcodes = await _scanner.processImage(inputImage);

      debugPrint('CCCD QR COUNT: ${barcodes.length}');

      if (barcodes.isEmpty) {
        debugPrint('CCCD QR: Không tìm thấy, thử tiền xử lý ảnh...');
        
        final bytes = await File(imagePath).readAsBytes();
        final original = img.decodeImage(bytes);
        if (original != null) {
          debugPrint('CCCD QR INPUT: ${original.width}x${original.height}');
          
          // Preprocess: Grayscale + contrast + resize if needed + quiet zone (border)
          img.Image processed = img.grayscale(original);
          processed = img.adjustColor(processed, contrast: 1.4);

          if (processed.width < 800) {
            processed = img.copyResize(processed, width: 800);
          } else if (processed.width > 2000) {
            processed = img.copyResize(processed, width: 1600);
          }

          // Add 24px white quiet zone border
          final bordered = img.Image(width: processed.width + 48, height: processed.height + 48);
          img.fill(bordered, color: img.ColorRgb8(255, 255, 255));
          img.compositeImage(bordered, processed, dstX: 24, dstY: 24);

          final tempPath = '${imagePath}_qr_prep.jpg';
          final tempFile = File(tempPath);
          await tempFile.writeAsBytes(img.encodeJpg(bordered, quality: 95));

          final prepInputImage = InputImage.fromFilePath(tempPath);
          barcodes = await _scanner.processImage(prepInputImage);
          debugPrint('CCCD QR COUNT sau preprocessing: ${barcodes.length}');

          try {
            if (await tempFile.exists()) {
              await tempFile.delete();
            }
          } catch (_) {}
        }
      }

      if (barcodes.isEmpty) {
        debugPrint('CCCD QR: Vẫn không tìm thấy mã QR sau preprocessing');
        return null;
      }

      final rawValue = barcodes.first.rawValue;
      if (rawValue == null || rawValue.isEmpty) return null;

      debugPrint('CCCD QR RAW: $rawValue');

      // Format: Số CCCD | Số CMND cũ | Họ tên | Ngày sinh (ddMMyyyy) | Giới tính | Địa chỉ | Ngày cấp (ddMMyyyy)
      final parts = rawValue.split('|');
      if (parts.length < 6) return CccdQrResult(rawData: rawValue);

      final idNumber = parts[0].trim();
      final oldIdNumber = parts.length > 1 ? parts[1].trim() : null;
      final fullName = parts.length > 2 ? parts[2].trim() : null;

      DateTime? dob;
      if (parts.length > 3 && parts[3].trim().length == 8) {
        final dobStr = parts[3].trim();
        final day = int.tryParse(dobStr.substring(0, 2));
        final month = int.tryParse(dobStr.substring(2, 4));
        final year = int.tryParse(dobStr.substring(4, 8));
        if (day != null && month != null && year != null) {
          dob = DateTime(year, month, day);
        }
      }

      final gender = parts.length > 4 ? parts[4].trim() : null;
      final address = parts.length > 5 ? parts[5].trim() : null;

      DateTime? issueDate;
      if (parts.length > 6 && parts[6].trim().length == 8) {
        final dateStr = parts[6].trim();
        final day = int.tryParse(dateStr.substring(0, 2));
        final month = int.tryParse(dateStr.substring(2, 4));
        final year = int.tryParse(dateStr.substring(4, 8));
        if (day != null && month != null && year != null) {
          issueDate = DateTime(year, month, day);
        }
      }

      return CccdQrResult(
        idNumber: idNumber.isNotEmpty ? idNumber : null,
        oldIdNumber: oldIdNumber?.isNotEmpty == true ? oldIdNumber : null,
        fullName: fullName?.isNotEmpty == true ? fullName : null,
        dateOfBirth: dob,
        gender: gender?.isNotEmpty == true ? gender : null,
        address: address?.isNotEmpty == true ? address : null,
        issueDate: issueDate,
        rawData: rawValue,
      );
    } catch (e) {
      debugPrint('CCCD QR Error: $e');
      return null;
    }
  }

  Future<void> dispose() async {
    await _scanner.close();
  }
}
