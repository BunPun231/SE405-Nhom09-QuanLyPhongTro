import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/services/meter_reading_service.dart';

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  test('duyệt tất cả: gửi thẳng danh sách id như backend yêu cầu', () async {
    Object? posted;
    await http.runWithClient(() => MeterReadingApi.bulkApprove([21, 22]), () => MockClient((req) async {
          expect(req.url.path, '/api/v1/meter-readings/bulk-approve');
          posted = jsonDecode(req.body);
          return _json([]);
        }));
    expect(posted, [21, 22]);
  });

  test('khách thuê báo chỉ số: gửi kèm ảnh đồng hồ', () async {
    Map<String, dynamic>? posted;
    await http.runWithClient(
      () => MeterReadingApi.submit(
        roomId: 10,
        serviceId: 5,
        billingMonth: '2026-12-01',
        newReading: 120,
        base64Image: 'QUJD',
        mimeType: 'image/png',
      ),
      () => MockClient((req) async {
        posted = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({'id': 1, 'roomId': 10, 'serviceId': 5, 'billingMonth': '2026-12-01', 'newReading': 120, 'status': 'PENDING'});
      }),
    );
    expect(posted?['base64Image'], 'QUJD');
    expect(posted?['mimeType'], 'image/png');
    expect(posted?['newReading'], 120);
  });
}
