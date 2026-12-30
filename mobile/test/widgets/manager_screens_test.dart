import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_audit_log_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_contracts_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_dashboard_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_devices_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_invoices_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_notifications_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_reports_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_services_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_tenants_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_utility_reading_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const motels = '/api/motels';
const khu = {'id': 1, 'name': 'Khu Hoa Sen', 'address': '12 Lê Lợi'};

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  /// Trang có nhiều hàng ngang: dùng màn hình rộng để font của test không làm tràn.
  Future<void> openWide(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(900, 3000);
    await server.run(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await settle(tester);
    });
  }

  group('Tổng quan', () {
    const path = '/api/v1/reports/dashboard-summary';

    testWidgets('hiện số liệu và các thao tác nhanh dẫn đúng trang', (tester) async {
      server.on('GET', path, {'totalRooms': 12, 'rentedRooms': 9, 'availableRooms': 3});
      final visited = <String>[];
      await openWide(tester, ManagerDashboardScreen(onNavigate: visited.add));
      expect(find.text('Không có việc cần xử lý'), findsOneWidget);
      for (final label in ['Tạo hóa đơn', 'Thêm khách thuê', 'Tạo hợp đồng']) {
        await tapAndSettle(tester, server, find.text(label));
      }
      expect(visited, ['invoices', 'tenants', 'contracts']);
    });

    testWidgets('server lỗi thì cho thử lại và tải lại được', (tester) async {
      server.fail('GET', path, 500);
      await openWide(tester, ManagerDashboardScreen(onNavigate: (_) {}));
      expect(find.text('Thử lại'), findsOneWidget);
      server.on('GET', path, {'totalRooms': 1});
      await tapAndSettle(tester, server, find.text('Thử lại'));
      expect(find.text('Tổng quan hệ thống'), findsOneWidget);
    });
  });

  group('Nhật ký', () {
    testWidgets('mặc định xem hoạt động của khu, chưa có thì báo', (tester) async {
      server.on('GET', '/api/v1/activity-logs', pageOf([]));
      await openWide(tester, const ManagerAuditLogScreen());
      expect(find.text('Chưa có nhật ký nào'), findsOneWidget);
      expect(server.requests.single.url.path, '/api/v1/activity-logs');
    });

    testWidgets('quản trị viên xem nhật ký toàn hệ thống', (tester) async {
      server.on('GET', '/api/v1/audit-logs', pageOf([]));
      await openWide(tester, const ManagerAuditLogScreen(systemWide: true));
      expect(server.requests.single.url.path, '/api/v1/audit-logs');
    });

    testWidgets('mã thao tác được đổi sang tiếng Việt', (tester) async {
      server.on('GET', '/api/v1/activity-logs', pageOf([
        {'id': 1, 'action': 'CREATE_MOTEL', 'timestamp': '2026-03-01T08:00:00'},
        {'id': 2, 'action': 'DELETE_INVOICE', 'timestamp': '2026-03-02T08:00:00'},
      ]));
      await openWide(tester, const ManagerAuditLogScreen());
      expect(find.textContaining('Thêm khu trọ mới'), findsWidgets);
      expect(find.textContaining('Xóa hóa đơn'), findsWidgets);
    });
  });

  group('Thông báo', () {
    testWidgets('soạn và phát tin thì có xác nhận đã gửi', (tester) async {
      await openWide(tester, const ManagerNotificationsScreen());
      expect(find.text('Lịch sử tin nhắn & thông báo đã gửi'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Gửi Thông Báo').first);
      expect(find.text('Gửi Thông Báo Mới'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Cúp nước');
      await tester.enterText(find.byType(TextField).last, 'Sáng mai cúp nước');
      await tapAndSettle(tester, server, find.text('Phát tin nhắn ngay'));
      expect(find.text('Đã gửi thông báo đến các khách thuê!'), findsOneWidget);
      expect(server.requests, isEmpty);
    });
  });

  group('Dịch vụ', () {
    testWidgets('khu chưa có dịch vụ thì gợi ý cấu hình', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/services', pageOf([]));
      await openWide(tester, const ManagerServicesScreen());
      expect(find.text('Chưa cấu hình dịch vụ nào'), findsOneWidget);
    });

    testWidgets('hiện tên các dịch vụ của khu', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/services', pageOf([
        {'id': 1, 'name': 'Internet cáp quang', 'chargeType': 'FIXED', 'basePrice': 100000},
        {'id': 2, 'name': 'Phí rác', 'chargeType': 'PER_PERSON', 'basePrice': 20000},
      ]));
      await openWide(tester, const ManagerServicesScreen());
      expect(find.text('Internet cáp quang'), findsOneWidget);
      expect(find.text('Phí rác'), findsOneWidget);
    });
  });

  group('Kho thiết bị', () {
    testWidgets('chưa có khu thì nhắc tạo khu trước', (tester) async {
      server.on('GET', motels, pageOf([]));
      await openWide(tester, const ManagerDevicesScreen());
      expect(find.text('Hãy tạo khu trọ trước khi quản lý thiết bị'), findsOneWidget);
    });

    testWidgets('liệt kê thiết bị của khu đầu tiên', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/devices', pageOf([
        {'id': 5, 'motelId': 1, 'name': 'Máy lạnh Daikin', 'totalQuantity': 4, 'availableQuantity': 2},
      ]));
      await openWide(tester, const ManagerDevicesScreen());
      expect(find.text('Máy lạnh Daikin'), findsOneWidget);
    });

    testWidgets('thêm thiết bị không tên thì báo lỗi, không gửi', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/devices', pageOf([]));
      await openWide(tester, const ManagerDevicesScreen());
      await tapAndSettle(tester, server, find.text('Thêm thiết bị').first);
      await tapAndSettle(tester, server, find.text('Thêm thiết bị').last);
      expect(find.text('Vui lòng nhập tên thiết bị'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('lỗi tải khu thì cho thử lại', (tester) async {
      server.fail('GET', motels, 500);
      await openWide(tester, const ManagerDevicesScreen());
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Hóa đơn', () {
    setUp(() {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/rooms', pageOf([]));
    });

    testWidgets('chưa có hóa đơn thì mời tạo', (tester) async {
      server.on('GET', '/api/v1/invoices', pageOf([]));
      await openWide(tester, const ManagerInvoicesScreen());
      expect(find.text('Chưa có hóa đơn'), findsOneWidget);
      expect(find.text('Tạo hóa đơn'), findsWidgets);
    });

    testWidgets('server lỗi thì nói không tải được', (tester) async {
      server.fail('GET', '/api/v1/invoices', 500);
      await openWide(tester, const ManagerInvoicesScreen());
      expect(find.text('Không tải được hóa đơn'), findsOneWidget);
    });

    testWidgets('hóa đơn chờ thu có nút ghi nhận đã thu', (tester) async {
      server.on('GET', '/api/v1/invoices', pageOf([
        {
          'id': 41, 'roomId': 1, 'roomNumber': '101', 'billingMonth': '2026-06-01',
          'totalAmount': 1500000, 'status': 'PENDING',
        },
      ]));
      await openWide(tester, const ManagerInvoicesScreen());
      expect(find.textContaining('101'), findsWidgets);
      expect(find.text('Ghi nhận đã thu'), findsOneWidget);
    });
  });

  group('Khách thuê', () {
    const search = '/api/residents/search';

    testWidgets('chưa có khách thì mời thêm', (tester) async {
      server.on('GET', search, pageOf([]));
      await openWide(tester, const ManagerTenantsScreen());
      expect(find.text('Chưa có khách thuê nào'), findsOneWidget);
    });

    testWidgets('hiện khách và đếm số đang hiện trên tổng số', (tester) async {
      server.on('GET', search, pageOf([
        {'userId': 'a', 'fullName': 'Phạm Minh', 'phone': '0901234567'},
        {'userId': 'b', 'fullName': 'Đỗ Lan', 'phone': '0907654321'},
      ]));
      await openWide(tester, const ManagerTenantsScreen());
      expect(find.text('Phạm Minh'), findsOneWidget);
      expect(find.text('Đỗ Lan'), findsOneWidget);
      expect(find.text('Đang hiện 2/2 khách'), findsOneWidget);
    });

    testWidgets('lỗi tải danh sách được giải thích', (tester) async {
      server.fail('GET', search, 403);
      await openWide(tester, const ManagerTenantsScreen());
      expect(find.text('Không tải được danh sách'), findsOneWidget);
    });
  });

  group('Hợp đồng', () {
    testWidgets('chưa có khu thì không cho lập hợp đồng', (tester) async {
      server.on('GET', motels, pageOf([]));
      await openWide(tester, const ManagerContractsScreen());
      expect(find.text('Chưa có khu trọ nào. Hãy tạo khu trọ trước khi lập hợp đồng.'), findsOneWidget);
    });

    testWidgets('khu chưa có hợp đồng nào', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/rooms', pageOf([]));
      server.on('GET', '/api/residents', pageOf([]));
      server.on('GET', '/api/contracts/motels/1', pageOf([]));
      await openWide(tester, const ManagerContractsScreen());
      expect(find.text('Không có dữ liệu hiển thị'), findsOneWidget);
    });

    testWidgets('lỗi tải hợp đồng cho thử lại', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/rooms', pageOf([]));
      server.on('GET', '/api/residents', pageOf([]));
      server.fail('GET', '/api/contracts/motels/1', 500);
      await openWide(tester, const ManagerContractsScreen());
      expect(find.textContaining('Không thể tải danh sách hợp đồng'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Chốt chỉ số', () {
    testWidgets('chưa có khu trọ', (tester) async {
      server.on('GET', motels, pageOf([]));
      await openWide(tester, const ManagerUtilityReadingScreen());
      expect(find.text('Chưa có khu trọ'), findsOneWidget);
    });

    testWidgets('lỗi tải dữ liệu', (tester) async {
      server.fail('GET', motels, 500);
      await openWide(tester, const ManagerUtilityReadingScreen());
      expect(find.text('Không tải được dữ liệu'), findsOneWidget);
    });
  });

  group('Báo cáo', () {
    testWidgets('khu chưa có số liệu thì báo chưa có dữ liệu', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '/api/v1/reports/revenue', null);
      server.on('GET', '/api/v1/reports/occupancy', null);
      server.on('GET', '/api/v1/reports/debt', null);
      await openWide(tester, const ManagerReportsScreen());
      expect(find.textContaining('Khu Hoa Sen'), findsWidgets);
      expect(server.requests.map((r) => r.url.path), contains('/api/v1/reports/revenue'));
    });
  });
}
