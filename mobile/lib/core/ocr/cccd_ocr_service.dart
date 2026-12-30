import 'mlkit_ocr_engine.dart';
import 'image_preprocessing.dart';
import 'ocr_validation.dart';

class CccdOcrResult {
  final String? idNumber;
  final String? fullName;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? address;
  final String processedImagePath;
  final String rawText;

  CccdOcrResult({
    this.idNumber,
    this.fullName,
    this.dateOfBirth,
    this.gender,
    this.address,
    required this.processedImagePath,
    required this.rawText,
  });
}

class CccdOcrService {
  final MlKitOcrEngine _engine = MlKitOcrEngine();

  Future<CccdOcrResult> extractFromIdCard(String imagePath) async {
    // 1. Auto-deskew
    final deskewedPath = await ImagePreprocessor.autoDeskew(imagePath, _engine);

    // 2. Enhance contrast
    final enhancedPath = await ImagePreprocessor.enhanceForCccd(deskewedPath);

    // 3. Recognize text
    final result = await _engine.recognizeText(enhancedPath);
    final text = result.fullText;

    // 4. Extract fields using Regex & heuristics
    final idNumber = OcrValidation.extractIdNumber(text);
    final dob = OcrValidation.extractDateOfBirth(text);

    // Full name heuristics: usually follows "Họ và tên / Full name" or capitalized lines near top
    String? fullName;
    final lines = result.lines;
    for (int i = 0; i < lines.length; i++) {
      final lineText = lines[i].text.trim();
      if (lineText.toLowerCase().contains('họ và tên') || lineText.toLowerCase().contains('full name')) {
        if (i + 1 < lines.length) {
          fullName = lines[i + 1].text.trim();
        }
      }
    }
    if (fullName == null && lines.isNotEmpty) {
      // Fallback: pick the first uppercase text line with length > 5 that isn't the ID number or numbers
      for (final line in lines) {
        final t = line.text.trim();
        if (t.length > 5 && t == t.toUpperCase() && !t.contains(RegExp(r'\d'))) {
          fullName = t;
          break;
        }
      }
    }

    // Address heuristics: line containing "Thường trú" or address keywords
    String? address;
    for (int i = 0; i < lines.length; i++) {
      final lineText = lines[i].text.trim();
      if (lineText.toLowerCase().contains('thường trú') || lineText.toLowerCase().contains('place of origin')) {
        // Collect subsequent lines until end or next major field
        final sb = StringBuffer();
        for (int j = i + 1; j < lines.length && j < i + 4; j++) {
          sb.write('${lines[j].text.trim()} ');
        }
        address = sb.toString().trim();
        break;
      }
    }

    await _engine.dispose();

    return CccdOcrResult(
      idNumber: idNumber,
      fullName: fullName,
      dateOfBirth: dob,
      gender: OcrValidation.genderPattern.firstMatch(text)?.group(0),
      address: address,
      processedImagePath: enhancedPath,
      rawText: text,
    );
  }
}
