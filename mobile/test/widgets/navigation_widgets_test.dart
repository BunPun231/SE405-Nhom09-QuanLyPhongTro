import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/core/session/user_session.dart';
import 'package:room_rental_mobile/presentation/widgets/mobile_bottom_nav.dart';
import 'package:room_rental_mobile/presentation/widgets/mobile_header.dart';
import 'package:room_rental_mobile/presentation/widgets/mobile_menu_drawer.dart';
import 'package:room_rental_mobile/presentation/widgets/role_selector_dialog.dart';

import '../support/fake_server.dart';

Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

void useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// Các mục thanh dưới của từng vai trò: nhãn -> mã trang.
const bottomItems = {
  UserRole.manager: {'Tổng quan': 'dashboard', 'Phòng trọ': 'rooms', 'Hóa đơn': 'invoices', 'Tài khoản': 'profile'},
  UserRole.tenant: {'Trang chủ': 'home', 'Hóa đơn': 'invoices', 'Báo sự cố': 'maintenance', 'Tài khoản': 'profile'},
  UserRole.technician: {'Công việc': 'tasks', 'Thiết bị': 'equipment', 'Tài khoản': 'profile'},
  UserRole.admin: {'Dashboard': 'admin-dashboard', 'Chủ trọ': 'admin-users', 'Nhật ký': 'audit-log', 'Cá nhân': 'profile'},
};

const drawerItems = {
  UserRole.manager: {
    'Tổng quan': 'dashboard',
    'Dãy trọ & Tòa nhà': 'motels',
    'Phòng trọ': 'rooms',
    'Khách thuê': 'tenants',
    'Hợp đồng': 'contracts',
    'Hóa đơn & VietQR': 'invoices',
    'Ghi số Điện Nước': 'utility-reading',
    'Bảo trì & Sự cố': 'maintenance',
    'Kỹ thuật viên': 'technicians',
    'Kho thiết bị': 'devices',
    'Đơn giá Dịch vụ': 'services',
    'Gửi thông báo': 'broadcast',
    'Thống kê & Báo cáo': 'analytics',
    'Nhật ký thao tác': 'audit-log',
    'Tài khoản': 'profile',
  },
  UserRole.tenant: {
    'Trang chủ': 'home',
    'Ghi số Điện Nước': 'utility-reading',
    'Hóa đơn': 'invoices',
    'Báo sự cố': 'maintenance',
    'Hợp đồng': 'contract',
    'Tài khoản': 'profile',
  },
  UserRole.technician: {'Danh sách công việc': 'tasks', 'Thiết bị': 'equipment', 'Tài khoản': 'profile'},
  UserRole.admin: {
    'SaaS Overview': 'admin-dashboard',
    'Người dùng': 'admin-users',
    'Nhật ký hệ thống': 'audit-log',
    'Tài khoản': 'profile',
  },
};

void main() {
  group('MobileBottomNav', () {
    for (final entry in bottomItems.entries) {
      testWidgets('${entry.key.name}: mỗi mục dẫn đúng trang', (tester) async {
        final visited = <String>[];
        await tester.pumpWidget(
            app(MobileBottomNav(currentRole: entry.key, currentPage: '', onNavigate: visited.add)));
        for (final label in entry.value.keys) {
          await tester.tap(find.text(label));
        }
        expect(visited, entry.value.values.toList());
      });
    }

    testWidgets('mục đang mở được in đậm, mục khác thì không', (tester) async {
      await tester.pumpWidget(
          app(MobileBottomNav(currentRole: UserRole.tenant, currentPage: 'invoices', onNavigate: (_) {})));
      FontWeight? weight(String label) => tester.widget<Text>(find.text(label)).style!.fontWeight;
      expect(weight('Hóa đơn'), FontWeight.bold);
      expect(weight('Trang chủ'), FontWeight.normal);
    });
  });

  group('MobileMenuDrawer', () {
    for (final entry in drawerItems.entries) {
      testWidgets('${entry.key.name}: bấm mục thì chuyển trang rồi đóng menu', (tester) async {
        useTallScreen(tester);
        final visited = <String>[];
        var closed = 0;
        await tester.pumpWidget(app(MobileMenuDrawer(
          isOpen: true,
          onClose: () => closed++,
          currentRole: entry.key,
          currentPage: '',
          onNavigate: visited.add,
        )));
        for (final label in entry.value.keys) {
          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
          await tester.pump();
        }
        expect(visited, entry.value.values.toList());
        expect(closed, entry.value.length);
      });
    }

    testWidgets('đang đóng thì không vẽ gì', (tester) async {
      await tester.pumpWidget(app(MobileMenuDrawer(
          isOpen: false, onClose: () {}, currentRole: UserRole.manager, currentPage: '', onNavigate: (_) {})));
      expect(find.text('Tổng quan'), findsNothing);
    });

    testWidgets('nút đóng gọi onClose mà không chuyển trang', (tester) async {
      var closed = 0;
      final visited = <String>[];
      await tester.pumpWidget(app(MobileMenuDrawer(
          isOpen: true,
          onClose: () => closed++,
          currentRole: UserRole.technician,
          currentPage: 'tasks',
          onNavigate: visited.add)));
      await tester.tap(find.byTooltip('Đóng menu'));
      expect(closed, 1);
      expect(visited, isEmpty);
    });

    testWidgets('không truyền onLogout thì không có nút đăng xuất', (tester) async {
      await tester.pumpWidget(app(MobileMenuDrawer(
          isOpen: true, onClose: () {}, currentRole: UserRole.technician, currentPage: '', onNavigate: (_) {})));
      expect(find.textContaining('Đăng xuất'), findsNothing);
    });
  });

  group('RoleSelectorDialog', () {
    const titles = {
      UserRole.manager: 'Chủ Trọ / Quản Lý',
      UserRole.tenant: 'Khách Thuê Trọ',
      UserRole.technician: 'Kỹ Thuật Viên',
      UserRole.admin: 'Quản Trị Hệ Thống (Admin)',
    };

    for (final entry in titles.entries) {
      testWidgets('chọn ${entry.key.name} trả đúng vai trò và đóng hộp thoại', (tester) async {
        useTallScreen(tester);
        UserRole? picked;
        await tester.pumpWidget(app(Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => RoleSelectorDialog(currentRole: UserRole.manager, onRoleSelected: (r) => picked = r),
            ),
            child: const Text('Mở'),
          ),
        )));
        await tester.tap(find.text('Mở'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(entry.value));
        await tester.pumpAndSettle();
        expect(picked, entry.key);
        expect(find.text('Chọn Vai Trò Trải Nghiệm'), findsNothing);
      });
    }
  });

  group('MobileHeader', () {
    useSignedInSession();
    tearDown(() => UserSession.displayName.value = null);

    MobileHeader header(UserRole role,
            {String name = 'Nguyễn Văn An', int unread = 0, VoidCallback? menu, VoidCallback? bell}) =>
        MobileHeader(
          currentRole: role,
          userName: name,
          unreadCount: unread,
          onOpenMenu: menu ?? () {},
          onOpenNotifications: bell ?? () {},
        );

    const roleTitles = {
      UserRole.tenant: 'Khách thuê',
      UserRole.technician: 'Kỹ thuật viên',
      UserRole.admin: 'Quản trị viên Hệ thống',
    };

    for (final entry in roleTitles.entries) {
      testWidgets('${entry.key.name}: hiện chức danh, tên và chữ cái đầu của tên gọi', (tester) async {
        await tester.pumpWidget(app(header(entry.key)));
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text('Nguyễn Văn An'), findsOneWidget);
        expect(find.text('A'), findsOneWidget);
      });
    }

    testWidgets('tên rỗng thì ảnh đại diện là chữ U', (tester) async {
      await tester.pumpWidget(app(header(UserRole.tenant, name: '   ')));
      expect(find.text('U'), findsOneWidget);
    });

    testWidgets('đổi tên hiển thị thì header cập nhật ngay', (tester) async {
      await tester.pumpWidget(app(header(UserRole.tenant)));
      UserSession.displayName.value = 'Trần Bình';
      await tester.pump();
      expect(find.text('Trần Bình'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
    });

    testWidgets('số thông báo chưa đọc nằm trong chú thích nút chuông', (tester) async {
      await tester.pumpWidget(app(header(UserRole.tenant, unread: 3)));
      expect(find.byTooltip('Thông báo, 3 chưa đọc'), findsOneWidget);
      await tester.pumpWidget(app(header(UserRole.tenant)));
      expect(find.byTooltip('Thông báo'), findsOneWidget);
    });

    testWidgets('nút menu và chuông gọi đúng hàm', (tester) async {
      var menu = 0, bell = 0;
      await tester.pumpWidget(app(header(UserRole.admin, menu: () => menu++, bell: () => bell++)));
      await tester.tap(find.byTooltip('Mở menu'));
      await tester.tap(find.byTooltip('Thông báo'));
      expect([menu, bell], [1, 1]);
    });

    testWidgets('chủ trọ thì tải danh sách khu, vai trò khác thì không', (tester) async {
      final server = FakeServer()
        ..on('GET', '/api/motels', {'content': [], 'page': 0, 'size': 50, 'totalElements': 0, 'totalPages': 0});
      await server.run(() async {
        await tester.pumpWidget(app(header(UserRole.tenant)));
        await tester.pumpAndSettle();
      });
      expect(server.requests, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await server.run(() async {
        await tester.pumpWidget(app(header(UserRole.manager)));
        await tester.pumpAndSettle();
      });
      expect(find.text('Chủ trọ / Quản lý'), findsOneWidget);
      expect(server.requests, isNotEmpty);
    });
  });
}
