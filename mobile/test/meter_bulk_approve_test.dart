import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_utility_reading_screen.dart';

http.Response _json(Object body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _page(List<Object> content) => {'content': content, 'totalElements': content.length, 'totalPages': 1};

void main() {
  testWidgets('duyệt tất cả: gửi thẳng danh sách id như backend yêu cầu', (tester) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Object? posted;
    final month = DateTime.now().toIso8601String().substring(0, 7);

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerUtilityReadingScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duyệt tất cả (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(ElevatedButton)));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          final path = req.url.path;
          if (path == '/api/v1/meter-readings/bulk-approve') {
            posted = jsonDecode(req.body);
            return _json([]);
          }
          if (path == '/api/motels') return _json(_page([{'id': 1, 'name': 'Khu A'}]));
          if (path.endsWith('/meter-readings')) {
            return _json(_page([
              for (final (id, serviceId) in [(21, 5), (22, 6)])
                {'id': id, 'roomId': 10, 'serviceId': serviceId, 'billingMonth': '$month-01', 'newReading': 120, 'status': posted == null ? 'PENDING' : 'APPROVED'},
            ]));
          }
          if (path.contains('service')) {
            return _json([
              {'id': 5, 'motelId': 1, 'name': 'Điện', 'chargeType': 'METERED'},
              {'id': 6, 'motelId': 1, 'name': 'Nước', 'chargeType': 'METERED'},
            ]);
          }
          return _json(_page([{'id': 10, 'motelId': 1, 'roomNumber': '101', 'status': 'RENTED', 'basePrice': 3000000}]));
        }));

    expect(posted, [21, 22]);
    expect(find.text('Đã duyệt tất cả 2 chỉ số!'), findsOneWidget);
    expect(find.textContaining('Duyệt tất cả ('), findsNothing);
  });
}
