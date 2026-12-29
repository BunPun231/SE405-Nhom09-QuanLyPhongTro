import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'ocr_validation.dart';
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

      debugPrint('CCCD QR COUNT (Tầng 1): ${barcodes.length}');

      // Tầng 2: Crop riêng góc trên bên phải (chứa QR) rồi quét lại
      if (barcodes.isEmpty) {
        debugPrint('CCCD QR (Tầng 2): Không tìm thấy ở tầng 1, thử crop góc trên bên phải...');
        
        final bytes = await File(imagePath).readAsBytes();
        final original = img.decodeImage(bytes);
        if (original != null) {
          final cropX = (original.width * 0.70).round();
          const cropY = 0;
          final cropW = (original.width * 0.30).round();
          final cropH = (original.height * 0.40).round();
          
          final qrCorner = img.copyCrop(original, x: cropX, y: cropY, width: cropW, height: cropH);
          final scaled = img.copyResize(qrCorner, width: qrCorner.width * 3, height: qrCorner.height * 3);
          
          final gray = img.grayscale(scaled);
          final contrasted = img.adjustColor(gray, contrast: 1.5); // contrast 150% (1.5)
          
          final bordered = img.Image(width: contrasted.width + 64, height: contrasted.height + 64);
          img.fill(bordered, color: img.ColorRgb8(255, 255, 255));
          img.compositeImage(bordered, contrasted, dstX: 32, dstY: 32);

          final tempCornerPath = '${imagePath}_qr_corner.jpg';
          final tempFile = File(tempCornerPath);
          await tempFile.writeAsBytes(img.encodeJpg(bordered, quality: 95));

          final cornerInputImage = InputImage.fromFilePath(tempCornerPath);
          barcodes = await _scanner.processImage(cornerInputImage);
          debugPrint('CCCD QR COUNT (Tầng 2): ${barcodes.length}');

          try {
            if (await tempFile.exists()) {
              await tempFile.delete();
            }
          } catch (_) {}
        }
      }

      // Tầng 3: Fallback sang Google ML Kit Text Recognition (OCR đọc chữ in trên CCCD)
      if (barcodes.isEmpty) {
        debugPrint('CCCD QR (Tầng 3): Không quét được QR ở Tầng 2, fallback sang Text Recognition (OCR)...');
        
        final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
        final recognizedText = await textRecognizer.processImage(inputImage);
        await textRecognizer.close();

        final fullText = recognizedText.text;
        debugPrint('CCCD OCR FULL TEXT: $fullText');

        final lines = fullText.split('\n');
        
        // idNumber: exact 12 digits or extract last 12 from 13+ digits
        String? idNumber;
        final dMatch = RegExp(r'\d{12}').firstMatch(fullText);
        if (dMatch != null) {
          idNumber = dMatch.group(0);
        } else {
          for (final line in lines) {
            if (RegExp(r'(Số|No)', caseSensitive: false).hasMatch(line)) {
              final digits = line.replaceAll(RegExp(r'\D'), '');
              if (digits.length >= 12) {
                idNumber = digits.substring(digits.length - 12);
                break;
              }
            }
          }
        }

        final dob = OcrValidation.extractDateOfBirth(fullText);

        // fullName: scan 1-3 lines after "Họ và tên"/"Full name", skip exclusions
        String? fullName;
        final excludePatterns = RegExp(r'(Quê quán|Place of origin|Địa chỉ|Ngày sinh|Date of birth|Giới tính|Giói tinh|Sex|CĂN CƯỚC|CÔNG DÂN|CỘNG HÒA|ĐỘC LẬP|VIỆT NAM|SOCIALIST|CITIZEN)', caseSensitive: false);
        for (int i = 0; i < lines.length - 1; i++) {
          if (RegExp(r'(Họ và tên|Full name)', caseSensitive: false).hasMatch(lines[i])) {
            for (int j = i + 1; j <= (i + 3 < lines.length ? i + 3 : lines.length - 1); j++) {
              final candidate = lines[j].trim();
              if (candidate.isEmpty) continue;
              if (excludePatterns.hasMatch(candidate)) continue;
              if (RegExp(r'^[A-ZÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ]+(\s+[A-ZÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ]+)*$').hasMatch(candidate)) {
                fullName = candidate;
                break;
              }
            }
            if (fullName != null) break;
          }
        }

        // gender: prioritize female variants on line containing Giới tính/Sex/Giói tinh
        String? gender;
        for (final line in lines) {
          if (RegExp(r'(Giới tính|Giói tinh|Sex)', caseSensitive: false).hasMatch(line)) {
            if (RegExp(r'\b(Nữ|Nu|Nừ|Nử)\b', caseSensitive: false).hasMatch(line)) {
              gender = 'Nữ';
              break;
            }
            if (RegExp(r'\bNam\b', caseSensitive: false).hasMatch(line)) {
              gender = 'Nam';
              break;
            }
          }
        }

        if (idNumber != null || fullName != null) {
          debugPrint('CCCD OCR SUCCESS: id=$idNumber, name=$fullName, dob=$dob, gender=$gender');
          return CccdQrResult(
            idNumber: idNumber,
            fullName: fullName,
            dateOfBirth: dob,
            gender: gender,
            rawData: 'OCR_FALLBACK: $fullText',
          );
        }

        debugPrint('CCCD OCR: Không trích xuất được thông tin từ Text Recognition');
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
