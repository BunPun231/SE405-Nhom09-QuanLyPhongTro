import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/screens/admin/admin_users_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_maintenance_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_motels_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_technicians_screen.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_tasks_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_maintenance_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const motels = '/api/motels';
const khu = {'id': 1, 'name': 'Khu A', 'address': '1 Lê Lợi'};

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Font của test rộng hơn font thật nên dùng màn hình rộng để hộp thoại không tràn.
    tester.view.physicalSize = const Size(1000, 3000);
    await server.run(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await settle(tester);
    });
  }

  Iterable<String> writes() =>
      server.requests.where((r) => r.method != 'GET').map((r) => '${r.method} ${r.url.path}');

  group('Quản trị khóa và mở tài khoản', () {
    const path = '/api/v1/admin/managers';

    testWidgets('khóa kèm lý do thì gửi lên server', (tester) async {
      server.on('GET', path, pageOf([
        {'id': 'm1', 'fullName': 'Chủ Một', 'status': 'ACTIVE'},
      ]));
      server.on('PATCH', '$path/m1/status', {'id': 'm1', 'status': 'LOCKED'});
      server.on('PUT', '$path/m1/status', {'id': 'm1', 'status': 'LOCKED'});
      server.on('POST', '$path/m1/status', {'id': 'm1', 'status': 'LOCKED'});
      await open(tester, const AdminUsersScreen());
      await tapAndSettle(tester, server, find.text('Khóa tài khoản'));
      await tester.enterText(find.byType(TextField).last, 'Vi phạm điều khoản');
      await tapAndSettle(tester, server, find.text('Xác nhận khóa'));
      expect(writes().single, endsWith('$path/m1/status'));
      expect(server.requests.firstWhere((r) => r.method != 'GET').body, contains('Vi phạm điều khoản'));
    });
  });

  group('Chủ trọ quản lý kỹ thuật viên', () {
    const path = '/api/technicians';

    setUp(() {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', path, pageOf([
        {'userId': 't1', 'fullName': 'Thợ Điện', 'phone': '0911111111'},
      ]));
    });

    Future<void> choose(WidgetTester tester, String entry) async {
      await open(tester, const ManagerTechniciansScreen());
      await tapAndSettle(tester, server, find.byType(PopupMenuButton<String>));
      await tapAndSettle(tester, server, find.text(entry).last);
    }

    testWidgets('reset mật khẩu nói rõ mật khẩu mới là số điện thoại', (tester) async {
      server.on('POST', '$path/t1/reset-password', null);
      await choose(tester, 'Reset mật khẩu');
      expect(find.textContaining('(0911111111)'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Reset'));
      expect(writes().single, endsWith('$path/t1/reset-password'));
    });

    testWidgets('bấm Hủy ở hộp thoại reset thì không gửi', (tester) async {
      await choose(tester, 'Reset mật khẩu');
      await tapAndSettle(tester, server, find.text('Hủy'));
      expect(writes(), isEmpty);
    });

    testWidgets('khóa tài khoản cảnh báo không mở lại được trên app', (tester) async {
      await choose(tester, 'Khóa tài khoản');
      expect(find.textContaining('không thể hoàn tác trên ứng dụng'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Hủy'));
      expect(writes(), isEmpty);
    });
  });

  group('Chủ trọ xóa khu trọ', () {
    setUp(() => server.on('GET', motels, pageOf([khu])));

    Future<void> openDelete(WidgetTester tester) async {
      await open(tester, const ManagerMotelsScreen());
      await tapAndSettle(tester, server, find.byType(PopupMenuButton<String>));
      await tapAndSettle(tester, server, find.text('Xóa khu trọ'));
      expect(find.text('Xác nhận xóa khu trọ?'), findsOneWidget);
    }

    testWidgets('hủy thì khu vẫn còn', (tester) async {
      await openDelete(tester);
      await tapAndSettle(tester, server, find.text('Hủy'));
      expect(writes(), isEmpty);
    });

    testWidgets('xác nhận thì gọi DELETE và báo đã xóa', (tester) async {
      server.on('DELETE', '$motels/1', null);
      await openDelete(tester);
      await tapAndSettle(tester, server, find.text('Xác nhận xóa'));
      expect(writes().single, endsWith('$motels/1'));
      expect(find.text('Đã xóa khu trọ "Khu A" thành công'), findsOneWidget);
    });

    testWidgets('server từ chối thì báo lỗi khi xóa', (tester) async {
      server.fail('DELETE', '$motels/1', 409);
      await openDelete(tester);
      await tapAndSettle(tester, server, find.text('Xác nhận xóa'));
      expect(find.textContaining('Lỗi khi xóa'), findsOneWidget);
    });
  });

  group('Phiếu bảo trì', () {
    const ticket = {'id': 3, 'roomNumber': '12', 'category': 'OTHER', 'status': 'OPEN', 'description': 'Hỏng khóa'};

    testWidgets('chủ trọ giao việc cho thợ đã chọn', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '/api/maintenance/motels/1/tickets', pageOf([ticket]));
      server.on('GET', '/api/technicians', pageOf([
        {'userId': 't1', 'fullName': 'Thợ Điện', 'phone': '0911111111'},
      ]));
      await open(tester, const ManagerMaintenanceScreen());
      await tapAndSettle(tester, server, find.textContaining('Giao').first);
      expect(find.text('Xác Nhận Giao Việc'), findsOneWidget);
    });

    testWidgets('lọc theo trạng thái không có phiếu thì nói rõ', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '/api/maintenance/motels/1/tickets', pageOf([ticket]));
      await open(tester, const ManagerMaintenanceScreen());
      await tapAndSettle(tester, server, find.textContaining('(0)').first);
      expect(find.text('Không có phiếu ở trạng thái này'), findsOneWidget);
    });

    testWidgets('khách hủy phiếu thì gọi API hủy', (tester) async {
      server.on('GET', '/api/contracts/resident/user-1', []);
      server.on('GET', '/api/maintenance/my-tickets', pageOf([ticket]));
      server.on('POST', '/api/maintenance/tickets/3/cancel', ticket);
      server.on('PATCH', '/api/maintenance/tickets/3/cancel', ticket);
      server.on('PUT', '/api/maintenance/tickets/3/cancel', ticket);
      await open(tester, const TenantMaintenanceScreen());
      await tapAndSettle(tester, server, find.text('Hủy phiếu'));
      await tapAndSettle(tester, server, find.text('Hủy phiếu').last);
      expect(writes().single, endsWith('/api/maintenance/tickets/3/cancel'));
    });

    testWidgets('khách chưa có hợp đồng thì không được báo sự cố', (tester) async {
      server.on('GET', '/api/contracts/resident/user-1', []);
      server.on('GET', '/api/maintenance/my-tickets', pageOf([]));
      await open(tester, const TenantMaintenanceScreen());
      await tapAndSettle(tester, server, find.text('Tạo Báo Cáo'));
      expect(find.text('Bạn cần có hợp đồng đang hiệu lực để báo sự cố'), findsOneWidget);
      expect(find.text('Báo Cáo Sự Cố Mới'), findsNothing);
    });

    testWidgets('khách gửi báo cáo thiếu mô tả thì không gửi', (tester) async {
      server.on('GET', '/api/contracts/resident/user-1', [
        {'id': 7, 'roomId': 1, 'motelId': 1, 'roomNumber': '101', 'status': 'ACTIVE'},
      ]);
      server.on('GET', '/api/maintenance/my-tickets', pageOf([]));
      await open(tester, const TenantMaintenanceScreen());
      await tapAndSettle(tester, server, find.text('Tạo Báo Cáo'));
      expect(find.text('Báo Cáo Sự Cố Mới'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Gửi Báo Cáo'));
      expect(writes(), isEmpty);
      expect(find.text('Báo Cáo Sự Cố Mới'), findsOneWidget);
    });

    testWidgets('thợ mở phiếu hoàn thành thấy ô ghi chú và vật tư', (tester) async {
      server.on('GET', '/api/maintenance/my-tasks', pageOf([
        {'id': 8, 'motelId': 1, 'roomNumber': '9', 'category': 'OTHER', 'status': 'PROCESSING'},
      ]));
      server.on('GET', '/api/motels/1/devices', pageOf([
        {'id': 2, 'motelId': 1, 'name': 'Ổ khóa', 'totalQuantity': 5, 'availableQuantity': 4},
      ]));
      await open(tester, const TechnicianTasksScreen());
      await tapAndSettle(tester, server, find.textContaining('Hoàn Thành').first);
      expect(find.text('Ghi chú xử lý'), findsOneWidget);
      expect(find.text('Không dùng vật tư'), findsOneWidget);
      expect(writes(), isEmpty);
    });
  });
}
