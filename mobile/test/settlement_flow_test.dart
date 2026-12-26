import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/services/motel_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_contracts_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_invoices_screen.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _page(List<Object> content) => {'content': content, 'totalElements': content.length, 'totalPages': 1};

void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

const _lines = [
  {'id': 1, 'description': 'Gửi xe (tính 15/30 ngày)', 'quantity': 1, 'unitPrice': 100000, 'lineTotal': 100000, 'serviceId': 8},
  {'id': 2, 'description': 'Tiền phòng theo ngày', 'quantity': 1, 'unitPrice': 1500000, 'lineTotal': 1500000, 'serviceId': null},
];

/// Tổng 1.600.000đ, đã trừ 1.000.000đ tiền cọc nên khách còn phải đóng 600.000đ.
const _settlementInvoice = {
  'id': 100, 'contractId': 1, 'roomId': 10, 'roomNumber': '101', 'billingMonth': '2026-06-01',
  'totalAmount': 1600000, 'paidAmount': 0, 'balanceDeduction': 1000000, 'remainingAmount': 600000,
  'status': 'PENDING', 'invoiceType': 'SETTLEMENT', 'details': _lines,
};

const _motel = {'id': 1, 'name': 'Khu A', 'depositPercent': 50};
const _room = {'id': 10, 'motelId': 1, 'roomNumber': '101', 'status': 'EMPTY', 'basePrice': 3000000};

Map<String, dynamic> _contract(String status) => {
      'id': 1, 'roomId': 10, 'startDate': '2026-01-01', 'endDate': '2026-12-31', 'rentPrice': 3000000,
      'depositAmount': 1000000, 'depositStatus': 'PAID', 'status': status,
    };

void main() {
  testWidgets('hóa đơn tất toán: hiện cách tính và thu đúng số tiền đã trừ cọc', (tester) async {
    _bigScreen(tester);
    Map<String, dynamic>? payment;

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerInvoicesScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Tất toán'), findsOneWidget);
      expect(find.text('600.000đ'), findsNWidgets(2)); // thẻ hóa đơn và ô "Còn nợ"

      await tester.tap(find.text('Phòng 101'));
      await tester.pumpAndSettle();
      expect(find.text('Gửi xe (tính 15/30 ngày)'), findsWidgets);
      expect(find.text('Khấu trừ tiền cọc'), findsOneWidget);
      expect(find.text('-1.000.000đ'), findsOneWidget);
      expect(find.text('Số tiền khách cần đóng'), findsOneWidget);

      await tester.tap(find.text('Thu tiền 600.000đ'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '600000'), findsOneWidget);
      await tester.tap(find.text('Xác nhận thu tiền'));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          if (req.method == 'POST') {
            payment = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({});
          }
          if (req.url.path == '/api/motels') return _json(_page([_motel]));
          if (req.url.path == '/api/v1/invoices') return _json(_page([_settlementInvoice]));
          if (req.url.path == '/api/v1/invoices/100') return _json(_settlementInvoice);
          return _json({}, 404);
        }));

    expect(payment!['amount'], 600000);
  });

  testWidgets('lập hợp đồng: tiền cọc mặc định theo % của khu trọ', (tester) async {
    _bigScreen(tester);

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ManagerContractsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<RoomResult>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Khu A - P.101').last);
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          if (req.url.path == '/api/motels') return _json(_page([_motel]));
          if (req.url.path.endsWith('/rooms')) return _json(_page([_room]));
          return _json(_page([]));
        }));

    expect(find.widgetWithText(TextField, '3000000'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1500000'), findsOneWidget);
    expect(find.textContaining('50% giá thuê'), findsOneWidget);
  });

  group('lập hợp đồng: dịch vụ đi kèm', () {
    const services = [
      {'id': 7, 'motelId': 1, 'name': 'Điện', 'chargeType': 'METERED', 'mandatory': true},
      {'id': 8, 'motelId': 1, 'name': 'Gửi xe', 'chargeType': 'PER_QUANTITY', 'mandatory': false},
      {'id': 9, 'motelId': 1, 'name': 'Internet', 'chargeType': 'FIXED', 'mandatory': false},
    ];

    Future<void> pickRoomAndFillGuest(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(home: ManagerContractsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<RoomResult>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Khu A - P.101').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Nguyễn Văn A'), 'Trần Thị Bích');
      await tester.enterText(find.widgetWithText(TextField, '0901234567'), '0912345678');
      await tester.enterText(find.widgetWithText(TextField, '079090000000'), '079123456789');
      await tester.pumpAndSettle();
    }

    Future<void> tapCreate(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Tạo Hợp Đồng'));
      await tester.tap(find.text('Tạo Hợp Đồng'));
      await tester.pumpAndSettle();
    }

    testWidgets('gửi lên dịch vụ bắt buộc và dịch vụ phòng đang dùng kèm số lượng', (tester) async {
      _bigScreen(tester);
      final posts = <Map<String, dynamic>>[];

      await http.runWithClient(() async {
        await pickRoomAndFillGuest(tester);
        await tester.tap(find.byTooltip('Tăng số lượng Gửi xe'));
        await tester.pumpAndSettle();
        await tapCreate(tester);
      }, () => MockClient((req) async {
            if (req.method == 'POST' && req.url.path == '/api/contracts') {
              posts.add(jsonDecode(req.body) as Map<String, dynamic>);
              return _json({'id': 2});
            }
            if (req.url.path == '/api/motels') return _json(_page([_motel]));
            if (req.url.path.endsWith('/rooms')) return _json(_page([_room]));
            if (req.url.path == '/api/motels/1/services') return _json(_page(services));
            if (req.url.path == '/api/motels/1/services/by-room/10') return _json([services[1]]);
            return _json(_page([]));
          }));

      expect(posts, hasLength(1));
      expect(
        posts.single['serviceItems'],
        unorderedEquals([
          {'serviceId': 7, 'quantity': 1},
          {'serviceId': 8, 'quantity': 2},
        ]),
      );
    });

    testWidgets('không tải được dịch vụ thì báo lỗi và chưa cho tạo', (tester) async {
      _bigScreen(tester);
      final calls = <String>[];

      await http.runWithClient(() async {
        await pickRoomAndFillGuest(tester);
        expect(find.textContaining('Không tải được dịch vụ'), findsOneWidget);
        expect(find.text('Thử lại'), findsOneWidget);
        await tapCreate(tester);
      }, () => MockClient((req) async {
            calls.add('${req.method} ${req.url.path}');
            if (req.url.path == '/api/motels') return _json(_page([_motel]));
            if (req.url.path.endsWith('/rooms')) return _json(_page([_room]));
            if (req.url.path.startsWith('/api/motels/1/services')) return _json({'message': 'Lỗi máy chủ'}, 500);
            return _json(_page([]));
          }));

      expect(calls.where((c) => c.startsWith('POST')), isEmpty);
      expect(find.text('Chưa tải xong dịch vụ của phòng, vui lòng thử lại!'), findsOneWidget);
    });
  });

  group('hợp đồng chờ thanh lý', () {
    Future<List<String>> openSettlement(WidgetTester tester, {required bool hasInvoice}) async {
      _bigScreen(tester);
      final calls = <String>[];
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: ManagerContractsScreen()));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('P.101').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Thanh lý hợp đồng'));
        await tester.tap(find.text('Thanh lý hợp đồng'));
        await tester.pumpAndSettle();
      }, () => MockClient((req) async {
            calls.add('${req.method} ${req.url.path}');
            if (req.url.path == '/api/motels') return _json(_page([_motel]));
            if (req.url.path.endsWith('/rooms')) return _json(_page([_room]));
            if (req.url.path == '/api/contracts') return _json([_contract('PENDING_LIQUIDATION')]);
            if (req.url.path == '/api/v1/settlements/contract/1' && hasInvoice) {
              return _json({
                'deposit': 1000000, 'settlementInvoiceId': 100, 'totalAmount': 1600000,
                'balanceDeduction': 1000000, 'remainingAmount': 600000, 'details': _lines,
              });
            }
            return _json({}, 404);
          }));
      return calls;
    }

    testWidgets('đã xuất hóa đơn tất toán thì hiện đúng hóa đơn đó', (tester) async {
      final calls = await openSettlement(tester, hasInvoice: true);
      expect(calls, contains('GET /api/v1/settlements/contract/1'));
      expect(find.text('Hóa đơn tất toán #100'), findsOneWidget);
      expect(find.text('Khách cần đóng thêm'), findsOneWidget);
      expect(find.text('600.000đ'), findsOneWidget);
      expect(find.text('Tính toán thanh lý'), findsNothing);
    });

    testWidgets('mới báo chuyển đi, chưa có hóa đơn thì vẫn tính được', (tester) async {
      await openSettlement(tester, hasInvoice: false);
      expect(find.text('Tính toán thanh lý'), findsOneWidget);
    });
  });
}
