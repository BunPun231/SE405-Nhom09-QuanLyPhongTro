import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/widgets/proof_image.dart';

const _pngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
const _png = 'data:image/png;base64,$_pngBase64';


void main() {
  test('đóng gói và giải mã ảnh giữ nguyên dữ liệu, nhận đúng định dạng', () {
    final bytes = base64Decode(_pngBase64);
    expect(toDataImage(bytes), _png);
    expect(decodeDataImage(_png), bytes);
    expect(toDataImage(Uint8List.fromList([0xFF, 0xD8, 0xFF])), startsWith('data:image/jpeg;base64,'));
  });

  test('chuỗi không phải ảnh nhúng hoặc bị hỏng thì trả null', () {
    expect(decodeDataImage(null), isNull);
    expect(decodeDataImage('https://example.com/a.png'), isNull);
    expect(decodeDataImage('data:image/png;base64,@@@'), isNull);
  });
}
