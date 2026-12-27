import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';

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
  final BarcodeScanner _scanner = BarcodeScanner(formats: [BarcodeFormat.qrCode]);

  Future<CccdQrResult?> extractFromIdCard(String imagePath) async {
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final barcodes = await _scanner.processImage(inputImage);

      debugPrint('CCCD QR COUNT: ${barcodes.length}');

      if (barcodes.isEmpty) {
        debugPrint('CCCD QR: Không tìm thấy mã QR');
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