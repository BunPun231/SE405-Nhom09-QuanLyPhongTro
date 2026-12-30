import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/services/invoice_service.dart';
import 'package:room_rental_mobile/core/services/resident_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/invoice_widgets.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_contracts_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_tenants_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_form_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/meter/meter_room_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Các nghiệp vụ của màn hình cũ (module 6, 8, 9) phải còn trên giao diện mới.
http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _page(List<Object> content) =>
    {'content': content, 'page': 0, 'size': 20, 'number': 0, 'totalPages': 1, 'totalElements': content.length};

void _bigView(WidgetTester tester) {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1600, 3200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('khách thuê: danh sách hiện số dư', (tester) async {
    _bigView(tester);
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/balances')) return _json({'u-1': 250000});
      return _json(_page([
        {'userId': 'u-1', 'fullName': 'Nguyễn Văn An', 'phone': '0901001001', 'accountStatus': 'ACTIVE', 'residencyStatus': 'LIVING'},
      ]));
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerTenantsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Nguyễn Văn An'), findsOneWidget);
      expect(find.textContaining('Số dư 250.000'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => client);
  });

  testWidgets('khách thuê: quản lý sửa được họ tên, số CMND cũ không chặn lưu', (tester) async {
    _bigView(tester);
    Map<String, dynamic>? sent;
    final client = MockClient((req) async {
      if (req.body.isNotEmpty) sent = jsonDecode(req.body) as Map<String, dynamic>;
      return _json({'userId': 'u-1', 'fullName': 'Tên mới', 'phone': '0901001001', 'status': 'ACTIVE'});
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: TenantFormScreen(
          editing: ResidentResult(
              userId: 'u-1', fullName: 'Tên cũ', phone: '0901001001', idCardNumber: '123456789', status: 'ACTIVE'),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Tên cũ'), 'Tên mới');
      await tester.tap(find.text('Lưu thay đổi'));
      await tester.pumpAndSettle();
      expect(sent, {'fullName': 'Tên mới'});
    }, () => client);
  });

  testWidgets('hợp đồng: nhiều khu thì hiện hợp đồng của mọi khu, lọc được từng khu', (tester) async {
    _bigView(tester);
    Map<String, dynamic> contract(int id, int room) => {
          'id': id,
          'contractCode': 'HD-$id',
          'roomId': room,
          'primaryResidentUserId': 'u-$id',
          'startDate': '2026-01-01',
          'endDate': '2027-12-31',
          'rentPrice': 3000000,
          'depositAmount': 3000000,
          'depositStatus': 'PAID',
          'status': 'ACTIVE',
        };
    final client = MockClient((req) async {
      final path = req.url.path;
      if (path == '/api/contracts') return _json([contract(1, 11), contract(2, 22)]);
      if (path == '/api/contracts/motels/2') return _json(_page([contract(2, 22)]));
      if (path.endsWith('/motels')) {
        return _json(_page([
          {'id': 1, 'name': 'Khu A'},
          {'id': 2, 'name': 'Khu B'},
        ]));
      }
      if (path.contains('/rooms')) {
        final motel = path.contains('/motels/1/') ? 1 : 2;
        return _json(_page([
          {'id': motel * 11, 'motelId': motel, 'roomNumber': '${motel}01', 'status': 'RENTED'},
        ]));
      }
      return _json(_page([]));
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerContractsScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('HD-1'), findsOneWidget);
      expect(find.textContaining('HD-2'), findsOneWidget);
      expect(find.textContaining('Phòng 101, Khu A'), findsOneWidget);

      await tester.tap(find.text('Tất cả khu trọ').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Khu B').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('HD-1'), findsNothing);
      expect(find.textContaining('HD-2'), findsOneWidget);
    }, () => client);
  });

  testWidgets('hóa đơn: phân biệt tất toán với hàng tháng, giữ tiền hoàn khách', (tester) async {
    InvoiceResult invoice(String type, num remaining) => InvoiceResult.fromJson(
        {'id': 1, 'invoiceType': type, 'status': 'PAID', 'totalAmount': 100, 'remainingAmount': remaining});
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [InvoiceTypeTag(invoice('SETTLEMENT', -500)), InvoiceTypeTag(invoice('MONTHLY', 0))]),
    ));
    expect(find.text('Tất toán'), findsOneWidget);
    expect(find.text('Hàng tháng'), findsOneWidget);
    expect(invoice('SETTLEMENT', -500).refundAmount, 500);
    expect(invoice('SETTLEMENT', -500).remainingAmount, 0);
  });

  testWidgets('chỉ số: ghi cả phòng không cần ảnh, mục lỗi giữ bảng mở và không gửi lại mục đã lưu', (tester) async {
    _bigView(tester);
    final sent = <int>[];
    var failWater = true;
    final client = MockClient((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      final id = body['serviceId'] as int;
      expect(body.containsKey('base64Image'), isFalse);
      sent.add(id);
      if (id == 2 && failWater) return _json({'message': 'Lỗi thử'}, 400);
      return _json({'id': id, 'roomId': 7, 'serviceId': id, 'billingMonth': '2026-12-01', 'status': 'APPROVED'});
    });
    bool? result;
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showMeterRoomSheet(
                context,
                roomId: 7,
                roomLabel: '101',
                monthKey: '2026-12',
                isManager: true,
                items: const [
                  MeterRoomItem(serviceId: 1, serviceName: 'Điện', oldReading: 100),
                  MeterRoomItem(serviceId: 2, serviceName: 'Nước', oldReading: 10),
                ],
              ),
              child: const Text('mở'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('mở'));
      await tester.pumpAndSettle();

      Future<void> save() async {
        await tester.tap(find.text('Lưu tất cả'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pumpAndSettle();
      }

      await save();
      expect(find.text('Vui lòng nhập ít nhất một chỉ số mới.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('meter-room-input-1')), '90');
      await save();
      expect(find.textContaining('lớn hơn hoặc bằng chỉ số cũ'), findsOneWidget);
      expect(sent, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('meter-room-input-1')), '150');
      await tester.enterText(find.byKey(const ValueKey('meter-room-input-2')), '15');
      await save();
      expect(sent, [1, 2]);
      expect(find.textContaining('Chưa lưu được'), findsOneWidget);
      expect(result, isNull);

      failWater = false;
      await save();
      expect(sent, [1, 2, 2]);
      expect(result, isTrue);
    }, () => client);
  });
}
