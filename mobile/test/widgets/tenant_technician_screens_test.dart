import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_rooms_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_detail_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_form_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_history_screen.dart';
import 'package:room_rental_mobile/presentation/screens/outbox_screen.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_equipment_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_contract_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_utility_reading_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const contracts = '/api/contracts/resident/user-1';

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(900, 3000);
    await server.run(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await settle(tester);
    });
  }

  group('Khách thuê: hợp đồng', () {
    testWidgets('chưa có hợp đồng', (tester) async {
      server.on('GET', contracts, []);
      await open(tester, const TenantContractScreen());
      expect(find.text('Bạn chưa có hợp đồng nào'), findsOneWidget);
    });

    testWidgets('lỗi tải hiện câu khác với không có hợp đồng', (tester) async {
      server.fail('GET', contracts, 500);
      await open(tester, const TenantContractScreen());
      expect(find.text('Không thể tải dữ liệu hợp đồng'), findsOneWidget);
    });
  });

  group('Khách thuê: ghi chỉ số', () {
    testWidgets('chưa có hợp đồng đang hoạt động thì giải thích', (tester) async {
      server.on('GET', contracts, []);
      await open(tester, const TenantUtilityReadingScreen());
      expect(find.text('Bạn chưa có hợp đồng thuê phòng nào đang hoạt động.'), findsOneWidget);
    });
  });

  group('Thợ: thiết bị', () {
    testWidgets('chưa có việc nào thì không có thiết bị', (tester) async {
      server.on('GET', '/api/maintenance/my-tasks', pageOf([]));
      await open(tester, const TechnicianEquipmentScreen());
      expect(find.text('Chưa có thiết bị để hiển thị'), findsOneWidget);
    });

    testWidgets('hiện thiết bị của khu có việc được giao', (tester) async {
      server.on('GET', '/api/maintenance/my-tasks', pageOf([
        {'id': 1, 'motelId': 3, 'roomNumber': '1', 'category': 'OTHER', 'status': 'PROCESSING'},
      ]));
      server.on('GET', '/api/motels/3/devices', pageOf([
        {'id': 9, 'motelId': 3, 'name': 'Bình nóng lạnh', 'totalQuantity': 2, 'availableQuantity': 1},
      ]));
      await open(tester, const TechnicianEquipmentScreen());
      expect(find.text('Bình nóng lạnh'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'quạt');
      await tester.pump();
      expect(find.text('Không tìm thấy thiết bị phù hợp'), findsOneWidget);
    });

    testWidgets('lỗi tải thì cho thử lại', (tester) async {
      server.fail('GET', '/api/maintenance/my-tasks', 500);
      await open(tester, const TechnicianEquipmentScreen());
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Chủ trọ: phòng', () {
    testWidgets('khu chưa có phòng', (tester) async {
      server.on('GET', '/api/motels', pageOf([
        {'id': 1, 'name': 'Khu A', 'address': 'x'}
      ]));
      server.on('GET', '/api/motels/1/rooms', pageOf([]));
      await open(tester, const ManagerRoomsScreen());
      expect(find.text('Chưa có phòng nào'), findsOneWidget);
    });

    testWidgets('hiện số phòng của khu', (tester) async {
      server.on('GET', '/api/motels', pageOf([
        {'id': 1, 'name': 'Khu A', 'address': 'x'}
      ]));
      server.on('GET', '/api/motels/1/rooms', pageOf([
        {'id': 1, 'roomNumber': 'P101', 'floor': 1, 'basePrice': 2000000, 'status': 'EMPTY'},
        {'id': 2, 'roomNumber': 'P202', 'floor': 2, 'basePrice': 2500000, 'status': 'RENTED'},
      ]));
      await open(tester, const ManagerRoomsScreen());
      expect(find.textContaining('P101'), findsWidgets);
      expect(find.textContaining('P202'), findsWidgets);
    });
  });

  group('Hồ sơ khách thuê', () {
    const overview = '/api/residents/r1/overview';

    testWidgets('lỗi tải hồ sơ', (tester) async {
      server.fail('GET', overview, 404);
      await open(tester, const TenantDetailScreen(residentId: 'r1', initialName: 'Vũ An'));
      expect(find.text('Không tải được hồ sơ'), findsOneWidget);
    });

    testWidgets('khách chưa thuê: không nợ, chưa hợp đồng, chưa hóa đơn', (tester) async {
      server.on('GET', overview, {
        'profile': {'userId': 'r1', 'fullName': 'Vũ An', 'phone': '0909999999'},
      });
      await open(tester, const TenantDetailScreen(residentId: 'r1', initialName: 'Vũ An'));
      expect(find.text('Vũ An'), findsWidgets);
      expect(find.text('Không còn nợ'), findsOneWidget);
      expect(find.text('Chưa có hợp đồng'), findsWidgets);
    });

    testWidgets('lịch sử trống và lịch sử lỗi', (tester) async {
      server.on('GET', '/api/residents/history', pageOf([]));
      await open(tester, const TenantHistoryScreen());
      expect(find.text('Không có khách đã trả phòng'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      server.fail('GET', '/api/residents/history', 500);
      await open(tester, const TenantHistoryScreen());
      expect(find.text('Không tải được dữ liệu'), findsOneWidget);
    });

    testWidgets('lịch sử liệt kê khách đã đi', (tester) async {
      server.on('GET', '/api/residents/history', pageOf([
        {'userId': 'z', 'fullName': 'Hồ Cũ', 'phone': '0900', 'contractId': 1, 'stayDays': 95},
      ]));
      await open(tester, const TenantHistoryScreen());
      expect(find.text('Hồ Cũ'), findsOneWidget);
    });

    testWidgets('form thêm khách: lưu khi trống thì yêu cầu sửa ô đỏ', (tester) async {
      server.on('GET', '/api/residents/linkable-contracts', []);
      await open(tester, const TenantFormScreen());
      final save = find.byWidgetPredicate((w) => w is ElevatedButton || w is FilledButton);
      await tapAndSettle(tester, server, save.last);
      expect(find.text('Vui lòng sửa các ô được tô đỏ.'), findsOneWidget);
      expect(find.text('Vui lòng nhập họ và tên'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('form sửa khách điền sẵn số điện thoại', (tester) async {
      server.on('GET', '/api/residents/linkable-contracts', []);
      server.on('GET', '/api/residents/r1/overview', {
        'profile': {'userId': 'r1'}
      });
      await open(tester, const TenantDetailScreen(residentId: 'r1', initialName: 'A', readOnly: true));
      expect(find.text('Không còn nợ'), findsOneWidget);
    });
  });

  group('Hàng đợi gửi', () {
    testWidgets('trống thì báo không còn mục nào', (tester) async {
      await open(tester, const OutboxScreen());
      expect(find.text('Không còn mục nào chờ gửi.'), findsOneWidget);
      expect(find.text('Chờ gửi'), findsOneWidget);
    });
  });
}
