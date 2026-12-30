import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_rooms_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thẻ hợp đồng trong chi tiết phòng phải theo trạng thái vừa đổi ngay trong sheet,
/// không theo trạng thái lúc mở sheet.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );

  Map<String, dynamic> page(List<Object> content) => {
        'data': {'content': content, 'page': 0, 'size': 20, 'totalElements': content.length, 'totalPages': 1},
      };

  Map<String, dynamic> room(String status) => {
        'id': 1, 'hashid': 'r1', 'motelId': 1, 'roomNumber': '101', 'floor': 1,
        'basePrice': 3000000, 'status': status, 'currentResidentsCount': 0,
      };

  MockClient backend({required String roomStatus, bool rejectUpdate = false}) => MockClient((req) async {
        final path = req.url.path;
        if (path.startsWith('/api/contracts/')) return json(page([]));
        if (path.contains('/rooms/') && path.endsWith('/status')) {
          final status = (jsonDecode(req.body) as Map)['status'] as String;
          // Đúng như máy chủ: chỉ nhận các trạng thái của RoomStatus.
          if (!['EMPTY', 'DEPOSITED', 'RENTED', 'REPAIRING', 'OUT_OF_BUSINESS'].contains(status)) {
            return json({'code': 'BAD_REQUEST', 'message': 'Trạng thái phòng không hợp lệ: $status'}, 400);
          }
          return rejectUpdate
              ? json({'code': 'CONFLICT', 'message': 'Không đổi được trạng thái'}, 409)
              : json({'data': room(status)});
        }
        if (path.endsWith('/rooms')) {
          return json(page([room(roomStatus)]));
        }
        return json(page([
          {'id': 1, 'name': 'Khu A', 'address': 'HCM', 'totalFloors': 2},
        ]));
      });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openRoom(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ManagerRoomsScreen())));
    await settle(tester);
    await tester.tap(find.textContaining('101').first);
    await settle(tester);
    expect(find.text('Chưa có hợp đồng thuê'), findsOneWidget);
  }

  Future<void> changeStatus(WidgetTester tester, String label) async {
    await tester.tap(find.byType(DropdownButton<String>).last);
    await settle(tester);
    await tester.tap(find.text(label).last);
    await settle(tester);
  }

  testWidgets('Đổi phòng trống sang Sửa chữa thì ẩn nút Lập hợp đồng', (tester) async {
    await http.runWithClient(() async {
      await openRoom(tester);
      expect(find.text('Lập hợp đồng'), findsOneWidget);
      await changeStatus(tester, 'Sửa chữa');
      expect(find.text('Lập hợp đồng'), findsNothing);
    }, () => backend(roomStatus: 'EMPTY'));
  });

  testWidgets('Đổi phòng Sửa chữa sang Đặt cọc thì hiện nút Lập hợp đồng', (tester) async {
    await http.runWithClient(() async {
      await openRoom(tester);
      expect(find.text('Lập hợp đồng'), findsNothing);
      await changeStatus(tester, 'Đặt cọc');
      expect(find.text('Lập hợp đồng'), findsOneWidget);
    }, () => backend(roomStatus: 'REPAIRING'));
  });

  testWidgets('Đổi phòng Sửa chữa về Trống được máy chủ chấp nhận', (tester) async {
    await http.runWithClient(() async {
      await openRoom(tester);
      await changeStatus(tester, 'Trống');
      expect(find.text('Cập nhật trạng thái thành công!'), findsOneWidget);
      expect(find.text('Lập hợp đồng'), findsOneWidget);
    }, () => backend(roomStatus: 'REPAIRING'));
  });

  testWidgets('Máy chủ từ chối đổi trạng thái thì thẻ giữ nguyên', (tester) async {
    await http.runWithClient(() async {
      await openRoom(tester);
      await changeStatus(tester, 'Sửa chữa');
      expect(find.text('Không đổi được trạng thái'), findsOneWidget);
      expect(find.text('Lập hợp đồng'), findsOneWidget);
    }, () => backend(roomStatus: 'EMPTY', rejectUpdate: true));
  });
}
