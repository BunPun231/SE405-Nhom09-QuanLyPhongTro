import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/screens/admin/admin_dashboard_screen.dart';
import 'package:room_rental_mobile/presentation/screens/admin/admin_users_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/transaction_history_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_motels_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_technicians_screen.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_tasks_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_invoices_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_maintenance_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const managersPath = '/api/v1/admin/managers';
const techniciansPath = '/api/technicians';
const motelsPath = '/api/motels';
const myTasksPath = '/api/maintenance/my-tasks';
const myTicketsPath = '/api/maintenance/my-tickets';

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('Quản trị: danh sách chủ trọ', () {
    testWidgets('server lỗi thì hiện nút Thử lại và tải lại được', (tester) async {
      server.fail('GET', managersPath, 500);
      await openScreen(tester, server, const AdminUsersScreen());
      expect(find.text('Thử lại'), findsOneWidget);
      server.on('GET', managersPath, pageOf([]));
      await tapAndSettle(tester, server, find.text('Thử lại'));
      expect(find.text('Không có chủ trọ phù hợp'), findsOneWidget);
    });

    testWidgets('hiện chủ trọ kèm lý do bị khóa', (tester) async {
      server.on('GET', managersPath, pageOf([
        {'id': 'm1', 'fullName': 'Chủ Một', 'phone': '0900000001', 'status': 'ACTIVE'},
        {'id': 'm2', 'fullName': 'Chủ Hai', 'phone': '0900000002', 'status': 'LOCKED', 'lockReason': 'Nợ phí'},
      ]));
      await openScreen(tester, server, const AdminUsersScreen());
      expect(find.text('Chủ Một'), findsOneWidget);
      expect(find.text('Lý do khóa: Nợ phí'), findsOneWidget);
      expect(find.text('Mở khóa'), findsOneWidget);
      expect(find.textContaining('2 tài khoản chủ trọ'), findsOneWidget);
    });

    testWidgets('khóa tài khoản bắt buộc có lý do', (tester) async {
      server.on('GET', managersPath, pageOf([
        {'id': 'm1', 'fullName': 'Chủ Một', 'phone': '0900000001', 'status': 'ACTIVE'},
      ]));
      await openScreen(tester, server, const AdminUsersScreen());
      await tapAndSettle(tester, server, find.text('Khóa tài khoản'));
      expect(find.text('Khóa tài khoản chủ trọ?'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Xác nhận khóa'));
      expect(find.text('Khóa tài khoản chủ trọ?'), findsOneWidget);
      expect(server.requests.every((r) => r.method == 'GET'), isTrue);
      await tapAndSettle(tester, server, find.text('Hủy'));
      expect(find.text('Khóa tài khoản chủ trọ?'), findsNothing);
    });

    testWidgets('tổng quan báo chưa có ai và cho xem tất cả', (tester) async {
      server.on('GET', managersPath, pageOf([]));
      final visited = <String>[];
      await openScreen(tester, server, AdminDashboardScreen(onNavigate: visited.add));
      expect(find.text('Chưa có chủ trọ nào đăng ký'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Xem tất cả'));
      expect(visited, ['admin-users']);
    });

    testWidgets('tổng quan lỗi thì hiện nút Thử lại', (tester) async {
      server.fail('GET', managersPath, 503);
      await openScreen(tester, server, const AdminDashboardScreen());
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Chủ trọ: khu trọ', () {
    testWidgets('chưa có khu thì mời thêm khu', (tester) async {
      server.on('GET', motelsPath, pageOf([]));
      await openScreen(tester, server, const ManagerMotelsScreen());
      expect(find.text('Chưa có khu trọ nào'), findsOneWidget);
      expect(find.text('Thêm khu trọ'), findsWidgets);
    });

    testWidgets('liệt kê các khu theo tên và địa chỉ', (tester) async {
      server.on('GET', motelsPath, pageOf([
        {'id': 1, 'name': 'Khu Hoa Sen', 'address': '12 Lê Lợi'},
        {'id': 2, 'name': 'Khu Mai Vàng', 'address': '34 Trần Phú'},
      ]));
      await openScreen(tester, server, const ManagerMotelsScreen());
      expect(find.textContaining('Khu Hoa Sen'), findsWidgets);
      expect(find.textContaining('34 Trần Phú'), findsOneWidget);
      expect(find.text('Chưa có khu trọ nào'), findsNothing);
    });

    testWidgets('thêm khu mà thiếu địa chỉ thì không gửi', (tester) async {
      server.on('GET', motelsPath, pageOf([]));
      await openScreen(tester, server, const ManagerMotelsScreen());
      // Font của test rộng hơn font thật: tiêu đề hộp thoại cần màn hình rộng hơn để không tràn.
      tester.view.physicalSize = const Size(1800, 4000);
      await tapAndSettle(tester, server, find.text('Thêm khu trọ').first);
      await tester.enterText(find.byType(TextField).first, 'Khu mới');
      await tapAndSettle(tester, server, find.byType(ElevatedButton).last);
      expect(find.text('Vui lòng điền đủ Tên và Địa chỉ!'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });
  });

  group('Chủ trọ: kỹ thuật viên', () {
    setUp(() => server.on('GET', motelsPath, pageOf([])));

    testWidgets('chưa có ai thì hướng dẫn thêm', (tester) async {
      server.on('GET', techniciansPath, pageOf([]));
      await openScreen(tester, server, const ManagerTechniciansScreen());
      expect(find.text('Chưa có kỹ thuật viên'), findsOneWidget);
      expect(find.text('0 kỹ thuật viên'), findsOneWidget);
    });

    testWidgets('tìm kiếm lọc theo tên, không khớp thì báo', (tester) async {
      server.on('GET', techniciansPath, pageOf([
        {'userId': 't1', 'fullName': 'Thợ Điện', 'phone': '0911111111'},
        {'userId': 't2', 'fullName': 'Thợ Nước', 'phone': '0922222222'},
      ]));
      await openScreen(tester, server, const ManagerTechniciansScreen());
      expect(find.text('2 kỹ thuật viên'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '0922');
      await tester.pump();
      expect(find.text('Thợ Nước'), findsOneWidget);
      expect(find.text('Thợ Điện'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'không ai');
      await tester.pump();
      expect(find.text('Không tìm thấy kết quả'), findsOneWidget);
    });

    testWidgets('server lỗi thì cho thử lại', (tester) async {
      server.fail('GET', techniciansPath, 500);
      await openScreen(tester, server, const ManagerTechniciansScreen());
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Thợ: công việc', () {
    testWidgets('chưa được giao việc', (tester) async {
      server.on('GET', myTasksPath, pageOf([]));
      await openScreen(tester, server, const TechnicianTasksScreen());
      expect(find.text('Công Việc Sửa Chữa Được Giao'), findsOneWidget);
      expect(find.text('Chủ trọ sẽ giao việc cho bạn khi có sự cố'), findsOneWidget);
    });

    testWidgets('hiện phòng và mô tả của việc được giao', (tester) async {
      server.on('GET', myTasksPath, pageOf([
        {'id': 1, 'roomNumber': '305', 'category': 'PLUMBING', 'status': 'PROCESSING', 'description': 'Rò ống nước'},
      ]));
      await openScreen(tester, server, const TechnicianTasksScreen());
      expect(find.textContaining('Phòng 305'), findsOneWidget);
      expect(find.text('Rò ống nước'), findsOneWidget);
    });

    testWidgets('lỗi quyền hiện câu giải thích', (tester) async {
      server.fail('GET', myTasksPath, 403);
      await openScreen(tester, server, const TechnicianTasksScreen());
      expect(find.textContaining('không có quyền'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Khách: sự cố', () {
    setUp(() => server.on('GET', '/api/contracts/resident/user-1', []));

    testWidgets('chưa báo gì thì hướng dẫn tạo báo cáo', (tester) async {
      server.on('GET', myTicketsPath, pageOf([]));
      await openScreen(tester, server, const TenantMaintenanceScreen());
      expect(find.text('Chưa có sự cố nào'), findsOneWidget);
      expect(find.text('Tạo Báo Cáo'), findsOneWidget);
    });

    testWidgets('phiếu đang chờ có thể hủy, phải xác nhận trước', (tester) async {
      server.on('GET', myTicketsPath, pageOf([
        {'id': 4, 'roomNumber': '102', 'category': 'ELECTRICITY', 'status': 'OPEN', 'description': 'Mất điện'},
      ]));
      await openScreen(tester, server, const TenantMaintenanceScreen());
      expect(find.text('Mất điện'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Hủy phiếu'));
      expect(find.text('Hủy báo cáo sự cố?'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Giữ lại'));
      expect(find.text('Hủy báo cáo sự cố?'), findsNothing);
      expect(server.requests.every((r) => r.method == 'GET'), isTrue);
    });
  });

  group('Khách: hóa đơn', () {
    const path = '/api/v1/invoices/me';

    testWidgets('không có hóa đơn thì nói rõ', (tester) async {
      server.on('GET', path, pageOf([]));
      await openScreen(tester, server, const TenantInvoicesScreen());
      expect(find.text('Chưa có hóa đơn nào khớp bộ lọc.'), findsOneWidget);
    });

    testWidgets('hóa đơn chưa trả có nút thanh toán đúng số còn lại', (tester) async {
      server.on('GET', path, pageOf([
        {
          'id': 3, 'roomNumber': '201', 'billingMonth': '2026-05-01',
          'totalAmount': 2500000, 'paidAmount': 500000, 'status': 'PARTIAL',
        },
      ]));
      await openScreen(tester, server, const TenantInvoicesScreen());
      expect(find.text('Tháng 5/2026'), findsOneWidget);
      expect(find.text('Thanh toán 2.000.000đ'), findsOneWidget);
    });

    testWidgets('server lỗi thì cho thử lại', (tester) async {
      server.fail('GET', path, 500);
      await openScreen(tester, server, const TenantInvoicesScreen());
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Lịch sử giao dịch', () {
    testWidgets('tiêu đề đổi theo vai trò và báo khi chưa có giao dịch', (tester) async {
      server.on('GET', '/api/v1/payments/transactions', pageOf([]));
      await openScreen(tester, server, const TransactionHistoryScreen(isManager: false));
      expect(find.text('Lịch sử thanh toán'), findsOneWidget);
      expect(find.text('Các lần thanh toán sẽ hiển thị tại đây.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await openScreen(tester, server, const TransactionHistoryScreen(isManager: true));
      expect(find.text('Lịch sử giao dịch'), findsOneWidget);
    });
  });
}
