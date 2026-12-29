import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/ocr/ocr_validation.dart';

void main() {
  group('OcrValidation.cleanMeterDigits', () {
    test('thay ký tự nhầm lẫn TRƯỚC khi lọc chữ số', () {
      // O->0, I->1, S->5, B->8 rồi mới bỏ ký tự không phải số.
      expect(OcrValidation.cleanMeterDigits('O123'), '0123');
      expect(OcrValidation.cleanMeterDigits('I5B8'), '1588');
      expect(OcrValidation.cleanMeterDigits('S B O I'), '5801');
    });

    test('bỏ ký tự không phải chữ số (đơn vị, khoảng trắng, dấu chấm)', () {
      expect(OcrValidation.cleanMeterDigits('00123 kWh'), '00123');
      expect(OcrValidation.cleanMeterDigits('12 345'), '12345');
      expect(OcrValidation.cleanMeterDigits('123.456'), '123456');
    });

    test('giữ đúng dãy số bình thường', () {
      expect(OcrValidation.cleanMeterDigits('12345'), '12345');
    });
  });

  group('OcrValidation.isValidMeterReading', () {
    test('chấp nhận 3-7 chữ số', () {
      expect(OcrValidation.isValidMeterReading('123'), isTrue);
      expect(OcrValidation.isValidMeterReading('1234'), isTrue);
      expect(OcrValidation.isValidMeterReading('1234567'), isTrue);
    });

    test('từ chối ngoài khoảng 3-7', () {
      expect(OcrValidation.isValidMeterReading('12'), isFalse);
      expect(OcrValidation.isValidMeterReading('12345678'), isFalse);
      expect(OcrValidation.isValidMeterReading(''), isFalse);
    });
  });

  group('OcrValidation.extractIdNumber', () {
    test('bóc đúng số CCCD 12 chữ số', () {
      expect(OcrValidation.extractIdNumber('Số: 079123456789'), '079123456789');
      expect(OcrValidation.extractIdNumber('079 123 456 789'), '079123456789');
    });

    test('trả null khi không đủ 12 chữ số', () {
      expect(OcrValidation.extractIdNumber('07912345678'), isNull);
    });
  });

  group('OcrValidation.extractDateOfBirth', () {
    test('parse dd/MM/yyyy', () {
      final d = OcrValidation.extractDateOfBirth('Ngày sinh: 15/08/1990');
      expect(d, DateTime(1990, 8, 15));
    });

    test('chuẩn hoá dấu - và .', () {
      expect(OcrValidation.extractDateOfBirth('01-02-2000'), DateTime(2000, 2, 1));
      expect(OcrValidation.extractDateOfBirth('01.02.2000'), DateTime(2000, 2, 1));
    });
  });

  group('OcrValidation.isAdult', () {
    test('đủ 18 tuổi', () {
      expect(OcrValidation.isAdult(DateTime(2000, 1, 1), now: DateTime(2020, 1, 1)), isTrue);
    });

    test('chưa đủ 18 tuổi', () {
      expect(OcrValidation.isAdult(DateTime(2010, 1, 1), now: DateTime(2020, 1, 1)), isFalse);
    });
  });

  group('OcrValidation.isTechnicalLine', () {
    test('phát hiện các dòng thông số kỹ thuật', () {
      expect(OcrValidation.isTechnicalLine('DN 15'), isTrue);
      expect(OcrValidation.isTechnicalLine('PN10'), isTrue);
      expect(OcrValidation.isTechnicalLine('Qn 1.5 m3/h'), isTrue);
      expect(OcrValidation.isTechnicalLine('ISO 4064'), isTrue);
      expect(OcrValidation.isTechnicalLine('Class B'), isTrue);
      expect(OcrValidation.isTechnicalLine('0634'), isFalse);
    });
  });
}