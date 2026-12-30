import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_invoices_screen.dart';
import 'package:room_rental_mobile/presentation/widgets/viet_qr_payment_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _invoice(int id, String status, num paid) => {
      'id': id,
      'roomId': id,
      'roomNumber': '10$id',
      'billingMonth': '2026-12-01',
      'status': status,
      'totalAmount': 1000000,
      'paidAmount': paid,
      'remainingAmount': 1000000 - paid,
    };

void main() {
  testWidgets('thẻ hóa đơn chưa thu có nút Mã QR, bấm vào mở bảng VietQR', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(720, 2400); // rộng 360dp
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final client = MockClient((req) async {
      final content = req.url.path == '/api/v1/invoices' ? [_invoice(1, 'PENDING', 0), _invoice(2, 'PAID', 1000000)] : [];
      return http.Response(
        jsonEncode({'data': {'content': content, 'totalPages': 1, 'totalElements': content.length}}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerInvoicesScreen()));
      await tester.pumpAndSettle();
      // Hóa đơn đã thu đủ không có nút.
      expect(find.text('Mã QR'), findsOneWidget);
      expect(find.text('Ghi nhận đã thu'), findsOneWidget);

      // Font kiểm thử rộng hơn font thật nhiều, nên nới khung cho bảng VietQR.
      tester.view.physicalSize = const Size(1600, 2400);
      await tester.pump();
      await tester.tap(find.text('Mã QR'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VietQrPaymentSheet), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => client);
  });
}
