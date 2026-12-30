import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/contract_create_wizard.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lập hợp đồng phải gửi kèm dịch vụ, nếu không máy chủ hủy dịch vụ của phòng lúc thu cọc.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

  Map<String, dynamic> page(List<Object> content) => {
        'data': {'content': content, 'page': 0, 'size': 100, 'totalElements': content.length, 'totalPages': 1},
      };

  const services = [
    {'id': 7, 'motelId': 1, 'name': 'Điện', 'chargeType': 'METERED', 'mandatory': true},
    {'id': 8, 'motelId': 1, 'name': 'Gửi xe', 'chargeType': 'PER_QUANTITY', 'mandatory': false},
    {'id': 9, 'motelId': 1, 'name': 'Internet', 'chargeType': 'FIXED', 'mandatory': false},
  ];

  MockClient backend(List<Map<String, dynamic>> posts, {bool Function()? servicesFail}) => MockClient((req) async {
        final path = req.url.path;
        if (path.startsWith('/api/motels/1/services')) {
          if (servicesFail?.call() ?? false) return json({'message': 'Lỗi máy chủ'}, 500);
          return path.endsWith('/by-room/10') ? json({'data': [services[1]]}) : json(page(services));
        }
        if (path.endsWith('/rooms')) {
          return json(page([
            {'id': 10, 'motelId': 1, 'roomNumber': '101', 'floor': 1, 'basePrice': 3000000, 'status': 'EMPTY'},
          ]));
        }
        if (path == '/api/motels') {
          return json(page([
            {'id': 1, 'name': 'Khu A', 'address': 'HCM', 'totalFloors': 2},
          ]));
        }
        if (req.method == 'POST' && path == '/api/contracts') {
          posts.add(jsonDecode(req.body) as Map<String, dynamic>);
          return json({
            'data': {
              'id': 2, 'tenantId': 't', 'roomId': 10, 'primaryResidentUserId': 'u', 'rentPrice': 3000000,
              'startDate': '2026-06-01', 'endDate': '2027-06-01', 'depositAmount': 3000000,
              'depositStatus': 'UNPAID', 'status': 'DRAFT',
            },
          });
        }
        return json(page([]));
      });

  Future<void> next(WidgetTester tester, [String label = 'Tiếp tục']) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// Nhập khách mới, giữ phòng 101 đã chọn sẵn và đi tới bước Điều khoản.
  Future<void> openTerms(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: ContractCreateWizard(initialMotelId: 1, initialRoomId: 10)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Khách mới'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Họ và tên *'), 'Trần Thị Bích');
    await tester.enterText(find.widgetWithText(TextField, 'Số điện thoại *'), '0912345678');
    await tester.enterText(find.widgetWithText(TextField, 'Số CCCD/CMND *'), '079123456789');
    await next(tester);
    await next(tester);
  }

  testWidgets('gửi dịch vụ bắt buộc và dịch vụ phòng đang dùng kèm số lượng', (tester) async {
    final posts = <Map<String, dynamic>>[];
    await http.runWithClient(() async {
      await openTerms(tester);
      expect(find.text('Điện (bắt buộc)'), findsOneWidget);
      await tester.tap(find.byTooltip('Tăng số lượng Gửi xe'));
      await tester.pumpAndSettle();
      await next(tester);
      expect(find.text('Điện, Gửi xe × 2'), findsOneWidget);
      await next(tester);
      await tester.tap(find.text('Chờ thu cọc'));
      await tester.pumpAndSettle();
      await next(tester, 'Lưu hợp đồng');
    }, () => backend(posts));
    expect(
      posts.single['serviceItems'],
      unorderedEquals([
        {'serviceId': 7, 'quantity': 1},
        {'serviceId': 8, 'quantity': 2},
      ]),
    );
  });

  testWidgets('không tải được dịch vụ thì chưa cho đi tiếp, thử lại được', (tester) async {
    var fail = true;
    await http.runWithClient(() async {
      await openTerms(tester);
      expect(find.textContaining('Không tải được dịch vụ'), findsOneWidget);
      await next(tester);
      expect(find.text('Chưa tải xong dịch vụ của phòng, vui lòng thử lại'), findsOneWidget);
      expect(find.text('Xem trước hợp đồng'), findsNothing);
      fail = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await next(tester);
      expect(find.text('Xem trước hợp đồng'), findsOneWidget);
    }, () => backend([], servicesFail: () => fail));
  });
}
