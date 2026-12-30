import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_tenants_screen.dart';

void main() {
  testWidgets('đổi bộ lọc bị lỗi, tải lại thì hiện vòng xoay chứ không nháy danh sách cũ', (tester) async {
    Completer<http.Response>? retry;
    var fail = false;
    final client = MockClient((req) async {
      if (retry != null) return retry!.future;
      if (fail) return http.Response('{}', 500);
      if (req.url.path != '/api/residents/search') return http.Response('{"data":{}}', 200);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'data': {
              'content': [
                {'userId': 'u1', 'fullName': 'Lê Cường', 'phone': '0901', 'residencyStatus': 'LIVING'},
              ],
              'page': 0, 'size': 20, 'totalElements': 1, 'totalPages': 1,
            }
          })),
          200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerTenantsScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('Lê Cường'), findsOneWidget);

      fail = true;
      await tester.tap(find.text('Chờ vào ở'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Lê Cường'), findsNothing);

      retry = Completer();
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(find.textContaining('Lê Cường'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      retry!.complete(http.Response('{}', 500));
      await tester.pumpAndSettle();
    }, () => client);
  });
}
