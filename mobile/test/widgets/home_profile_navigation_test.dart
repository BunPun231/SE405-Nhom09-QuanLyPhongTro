import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/presentation/screens/main_navigation_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_profile_screen.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_profile_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_home_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_profile_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const contracts = '/api/contracts/resident/user-1';
const invoices = '/api/v1/invoices/me';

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

  group('Trang chủ khách thuê', () {
    testWidgets('chưa có hợp đồng và không nợ', (tester) async {
      server.on('GET', contracts, []);
      server.on('GET', invoices, pageOf([]));
      await open(tester, TenantHomeScreen(onNavigateTab: (_) {}));
      expect(find.text('Chưa có hợp đồng'), findsWidgets);
      expect(find.textContaining('Bạn không có hóa đơn nào chờ thanh toán'), findsOneWidget);
    });

    testWidgets('không tải được hóa đơn thì không nói là hết nợ', (tester) async {
      server.on('GET', contracts, []);
      server.fail('GET', invoices, 500);
      await open(tester, TenantHomeScreen(onNavigateTab: (_) {}));
      expect(find.textContaining('Chưa tải được hóa đơn'), findsOneWidget);
      expect(find.textContaining('Bạn không có hóa đơn nào chờ thanh toán'), findsNothing);
    });
  });

  group('Hồ sơ', () {
    testWidgets('khách thuê đăng xuất phải xác nhận', (tester) async {
      server.on('GET', contracts, []);
      var logouts = 0;
      await open(tester, TenantProfileScreen(onLogout: () => logouts++));
      await tapAndSettle(tester, server, find.textContaining('Đăng xuất').last);
      expect(find.text('Đăng xuất?'), findsOneWidget);
      expect(logouts, 0);
      await tapAndSettle(tester, server, find.widgetWithText(ElevatedButton, 'Đăng xuất').evaluate().isNotEmpty
          ? find.widgetWithText(ElevatedButton, 'Đăng xuất').last
          : find.text('Đăng xuất').last);
      expect(logouts, 1);
    });

    testWidgets('chủ trọ bấm đăng xuất thì hỏi lại', (tester) async {
      await open(tester, const ManagerProfileScreen());
      await tapAndSettle(tester, server, find.text('Đăng xuất').last);
      expect(find.text('Bạn có chắc muốn đăng xuất khỏi tài khoản?'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('chủ trọ đổi mật khẩu để trống thì nhắc nhập đủ', (tester) async {
      await open(tester, const ManagerProfileScreen());
      await tapAndSettle(tester, server, find.text('Đổi mật khẩu').first);
      await tapAndSettle(tester, server, find.text('Xác nhận'));
      expect(find.text('Vui lòng điền đầy đủ thông tin'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('thợ có mục tài khoản và đăng xuất', (tester) async {
      await open(tester, const TechnicianProfileScreen());
      expect(find.textContaining('Đăng xuất'), findsWidgets);
    });
  });

  group('Điều hướng chính', () {
    /// Gỡ màn hình để dừng bộ hẹn giờ đồng bộ trước khi test kết thúc.
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    const firstPage = {
      UserRole.technician: ('/api/maintenance/my-tasks', 'Công Việc Sửa Chữa Được Giao'),
      UserRole.admin: ('/api/v1/admin/managers', 'Hệ Thống SaaS Smart Room Rental'),
    };

    for (final entry in firstPage.entries) {
      testWidgets('${entry.key.name} vào đúng trang đầu', (tester) async {
        server.on('GET', entry.value.$1, pageOf([]));
        await open(tester, MainNavigationScreen(initialRole: entry.key, userName: 'Người Thử'));
        expect(find.text(entry.value.$2), findsOneWidget);
        expect(find.text('Người Thử'), findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('mở menu, chuyển trang rồi nút quay lại đưa về trang đầu', (tester) async {
      server.on('GET', '/api/maintenance/my-tasks', pageOf([]));
      await open(tester, const MainNavigationScreen(initialRole: UserRole.technician));
      await tapAndSettle(tester, server, find.byTooltip('Mở menu'));
      expect(find.text('Danh sách công việc'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Thiết bị').last);
      expect(find.text('Chưa có thiết bị để hiển thị'), findsOneWidget);
      await server.run(() async {
        await tester.binding.handlePopRoute();
        await settle(tester);
      });
      expect(find.text('Công Việc Sửa Chữa Được Giao'), findsOneWidget);
      await close(tester);
    });

    testWidgets('chuông thông báo mở bảng thông báo', (tester) async {
      server.on('GET', '/api/maintenance/my-tasks', pageOf([]));
      await open(tester, const MainNavigationScreen(initialRole: UserRole.technician));
      await tapAndSettle(tester, server, find.byTooltip('Thông báo'));
      expect(find.byIcon(Icons.notifications_none_rounded), findsWidgets);
      expect(find.byType(BottomSheet), findsOneWidget);
      await close(tester);
    });
  });
}
