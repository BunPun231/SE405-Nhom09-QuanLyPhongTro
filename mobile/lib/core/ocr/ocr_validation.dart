class OcrValidation {
  /// CCCD must be exactly 12 digits
  static final RegExp idNumberPattern = RegExp(r'\b\d{12}\b');

  /// dd/MM/yyyy date
  static final RegExp dobPattern = RegExp(r'\b\d{2}[/\-.]\d{2}[/\-.]\d{4}\b');

  static final RegExp genderPattern = RegExp(r'\b(Nam|Nữ|Nu|Male|Female)\b', caseSensitive: false);

  static final RegExp addressKeyword = RegExp(
    r'(Tỉnh|Thành phố|Quận|Huyện|Phường|Xã|Thị trấn|TP\.|Q\.|H\.)',
    caseSensitive: false,
  );

  /// Extract 12-digit CCCD number from text
  static String? extractIdNumber(String text) {
    final match = idNumberPattern.firstMatch(text.replaceAll(RegExp(r'[ .]'), ''));
    return match?.group(0);
  }

  /// Extract date of birth (dd/MM/yyyy) and normalize to DateTime
  static DateTime? extractDateOfBirth(String text) {
    final match = dobPattern.firstMatch(text);
    if (match == null) return null;
    final normalized = match.group(0)!.replaceAll(RegExp(r'[-.]'), '/');
    final parts = normalized.split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    try {
      return DateTime(year, month, day);
    } catch (_) {
      return null;
    }
  }

  /// Age check: must be >= 18
  static bool isAdult(DateTime dob, {DateTime? now}) {
    final today = now ?? DateTime.now();
    int age = today.year - dob.year;
    if (today.month < dob.month || (today.month == dob.month && today.day < dob.day)) {
      age--;
    }
    return age >= 18;
  }

  /// Correct common OCR digit-confusion characters, then strip non-digits.
  /// Order matters: substitution FIRST, strip SECOND.
  static String cleanMeterDigits(String rawText) {
    var cleaned = rawText
        .replaceAll(RegExp(r'[OoQ]'), '0')
        .replaceAll(RegExp(r'[IlL|!]'), '1')
        .replaceAll(RegExp(r'[Ss]'), '5')
        .replaceAll('B', '8')
        .replaceAll('Z', '2')
        .replaceAll('G', '6');
    cleaned = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
    return cleaned;
  }

  /// A valid meter reading has 4..7 digits
  static bool isValidMeterReading(String digits) {
    return digits.length >= 4 && digits.length <= 7;
  }

  /// Check if line contains technical specification keywords for water/electricity meters
/// Check if line contains technical specification keywords or power-of-10 multiplier rows for water/electricity meters
  static bool isTechnicalLine(String line) {
    final lower = line.toLowerCase().trim();
    if (lower.isEmpty) return false;

    // Check 1-letter unit words with word boundaries
    if (RegExp(r'(v|a)', caseSensitive: false).hasMatch(lower)) return true;

    // Check technical keywords
    const keywords = [
      'dn', 'qn', 'pn', 'ps', 'bar', 'bac', 'lxs', 'iso', 'class', 'tp', 'x0',
      'kwh', 'hz', 'gb/t', 'electric', 'meter', 'co.ltd', 'thanh',
      'm3', 'mc'
    ];
    for (final kw in keywords) {
      if (lower.contains(kw)) return true;
    }

    // Check power-of-10 multiplier rows (10000, 1000, 100, 10, 1, 01 or long sequences of 0 and 1)
    final digitsOnly = lower.replaceAll(RegExp(r'[^0-9]'), '');
    if (['10000', '1000', '100', '10', '1', '01', '001', '0001'].contains(digitsOnly)) {
      return true;
    }
    if (digitsOnly.length > 7 && RegExp(r'^[01]+$').hasMatch(digitsOnly)) {
      return true;
    }

    return false;
  }
}