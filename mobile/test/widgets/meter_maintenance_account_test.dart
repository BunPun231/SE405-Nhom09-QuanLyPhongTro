import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/maintenance_service.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/meter/meter_widgets.dart';
import 'package:room_rental_mobile/presentation/widgets/account_widgets.dart';
import 'package:room_rental_mobile/presentation/widgets/maintenance_widgets.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

MaintenanceTicketResult ticket({
  String status = 'OPEN',
  String priority = 'URGENT',
  String? reporter = 'Khách An',
  String? technician,
}) =>
    MaintenanceTicketResult.fromJson({
      'id': 1,
      'roomNumber': '204',
      'category': 'PLUMBING',
      'description': 'Vòi nước rỉ',
      'status': status,
      'priority': priority,
      'reporterName': reporter,
      'technicianName': technician,
      'createdAt': '2026-04-01T09:30:00',
    });

void main() {
  group('Thành phần chỉ số', () {
    testWidgets('huy hiệu trạng thái hiện tiếng Việt', (tester) async {
      for (final pair in {'APPROVED': 'Đã duyệt', 'REJECTED': 'Bị từ chối', 'PENDING': 'Chờ duyệt'}.entries) {
        await tester.pumpWidget(app(MeterStatusBadge(pair.key)));
        expect(find.text(pair.value), findsOneWidget);
      }
    });

    testWidgets('dãy số hiện chỉ số cũ, mới và tiêu thụ kèm đơn vị', (tester) async {
      await tester.pumpWidget(
          app(const MeterNumbersRow(oldReading: 1200, newReading: 1350, consumption: 150, unit: 'kWh')));
      expect(find.text('1.200'), findsOneWidget);
      expect(find.text('1.350'), findsOneWidget);
      expect(find.text('150 kWh'), findsOneWidget);
    });

    testWidgets('chưa ghi chỉ số mới thì nói rõ', (tester) async {
      await tester.pumpWidget(app(const MeterNumbersRow(oldReading: 10, newReading: null, consumption: null)));
      expect(find.text('Chưa ghi'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
    });

    testWidgets('các kiểu thông báo giữ nội dung và phần phụ', (tester) async {
      await tester.pumpWidget(app(Column(children: [
        MeterNotice.warning('Chú ý', trailing: const Text('Xem')),
        MeterNotice.danger('Lỗi'),
        MeterNotice.success('Xong'),
        MeterNotice.info('Mẹo'),
      ])));
      for (final text in ['Chú ý', 'Xem', 'Lỗi', 'Xong', 'Mẹo']) {
        expect(find.text(text), findsOneWidget);
      }
    });

    testWidgets('màn hình trống có nút thử lại', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(MeterEmptyState(
          icon: Icons.bolt, title: 'Không có chỉ số', message: 'Thử sau', actionLabel: 'Thử lại', onAction: () => taps++)));
      await tester.tap(find.text('Thử lại'));
      expect(taps, 1);
      expect(find.text('Thử sau'), findsOneWidget);
    });

    testWidgets('chọn tháng và đổi năm', (tester) async {
      String? picked;
      await tester.pumpWidget(app(Builder(
        builder: (context) => MeterMonthButton(
          monthKey: '2024-03',
          onPressed: () async => picked = await pickMeterMonth(context, '2024-03'),
        ),
      )));
      await tester.tap(find.text('Tháng 3/2024'));
      await tester.pumpAndSettle();
      expect(find.text('Năm 2024'), findsOneWidget);
      await tester.tap(find.byTooltip('Năm trước'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('T5'));
      await tester.pumpAndSettle();
      expect(picked, '2023-05');
    });

    testWidgets('đóng bảng chọn tháng thì không đổi', (tester) async {
      String? picked = 'giữ';
      await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
            onPressed: () async => picked = await pickMeterMonth(context, '2024-03'), child: const Text('Mở')),
      )));
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });
  });

  group('Thành phần bảo trì', () {
    test('thời gian tương đối', () {
      final now = DateTime.now();
      expect(maintenanceTimeAgo(null), '');
      expect(maintenanceTimeAgo(now), 'Vừa xong');
      expect(maintenanceTimeAgo(now.subtract(const Duration(minutes: 5))), '5 phút trước');
      expect(maintenanceTimeAgo(now.subtract(const Duration(hours: 3))), '3 giờ trước');
      expect(maintenanceTimeAgo(now.subtract(const Duration(days: 2))), '2 ngày trước');
      expect(maintenanceTimeAgo(DateTime(2020, 1, 2)), '02/01/2020');
    });

    test('mỗi mức ưu tiên một màu', () {
      expect({'URGENT', 'HIGH', 'LOW', 'MEDIUM'}.map(maintenancePriorityColor).toSet(), hasLength(4));
    });

    testWidgets('chip trạng thái', (tester) async {
      for (final pair in {
        'COMPLETED': 'Đã Hoàn Thành',
        'PROCESSING': 'Đang Xử Lý',
        'CANCELLED': 'Đã Hủy',
        'ESCALATED': 'Cần Ưu Tiên',
        'OPEN': 'Chờ Xử Lý',
      }.entries) {
        await tester.pumpWidget(app(MaintenanceStatusChip(status: pair.key)));
        expect(find.text(pair.value), findsOneWidget);
      }
    });

    testWidgets('thẻ phiếu chỉ hiện người báo khi được yêu cầu', (tester) async {
      await tester.pumpWidget(app(MaintenanceTicketCard(ticket: ticket(technician: 'Thợ Bình'))));
      expect(find.text('Vòi nước rỉ'), findsOneWidget);
      expect(find.text('Thợ: Thợ Bình'), findsOneWidget);
      expect(find.text('Người báo: Khách An'), findsNothing);
      await tester.pumpWidget(app(MaintenanceTicketCard(ticket: ticket(), showReporter: true)));
      expect(find.text('Người báo: Khách An'), findsOneWidget);
    });

    testWidgets('thẻ bấm được và hiện các nút thao tác', (tester) async {
      var taps = 0, actions = 0;
      await tester.pumpWidget(app(MaintenanceTicketCard(
        ticket: ticket(),
        onTap: () => taps++,
        actions: [TextButton(onPressed: () => actions++, child: const Text('Nhận việc'))],
      )));
      await tester.tap(find.text('Vòi nước rỉ'));
      await tester.tap(find.text('Nhận việc'));
      expect([taps, actions], [1, 1]);
    });

    testWidgets('chi tiết phiếu chưa giao thợ ghi rõ', (tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
            onPressed: () => showMaintenanceTicketDetail(context, ticket()), child: const Text('Mở')),
      )));
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa giao thợ'), findsOneWidget);
      expect(find.text('01/04/2026 09:30'), findsOneWidget);
    });

    testWidgets('hộp chọn ảnh ẩn nút thêm khi đủ số lượng', (tester) async {
      await tester.pumpWidget(app(MaintenancePhotoPicker(files: const [], onChanged: (_) {}, maxCount: 0)));
      expect(find.byType(GestureDetector), findsNothing);
      await tester.pumpWidget(app(MaintenancePhotoPicker(files: const [], onChanged: (_) {})));
      await tester.tap(find.byType(GestureDetector));
      await tester.pumpAndSettle();
      expect(find.text('Chụp ảnh'), findsOneWidget);
    });

    testWidgets('dải lỗi chỉ hiện khi có thông báo', (tester) async {
      await tester.pumpWidget(app(const MaintenanceErrorBanner(null)));
      expect(find.byType(Text), findsNothing);
      await tester.pumpWidget(app(const MaintenanceErrorBanner('Mất kết nối')));
      expect(find.text('Mất kết nối'), findsOneWidget);
    });
  });

  group('Tài khoản', () {
    useSignedInSession();
    late FakeServer server;
    setUp(() => server = FakeServer());

    Future<void> open(WidgetTester tester, void Function(BuildContext) action) async {
      useTallScreen(tester);
      await server.run(() async {
        await tester.pumpWidget(app(Builder(
          builder: (context) => TextButton(onPressed: () => action(context), child: const Text('Mở')),
        )));
        await tester.tap(find.text('Mở'));
        await settle(tester);
      });
    }

    testWidgets('mục hồ sơ hiện tiêu đề, mô tả và bấm được', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(Column(children: [
        const ProfileSummaryCard(name: 'Trần Hà', badge: 'Chủ trọ'),
        const ProfileSectionTitle('Cài đặt'),
        ProfileMenuCard(tiles: [
          ProfileTile(icon: Icons.lock, color: Colors.blue, title: 'Đổi mật khẩu', subtitle: 'Bảo mật', onTap: () => taps++),
        ]),
      ])));
      expect(find.text('Trần Hà'), findsOneWidget);
      expect(find.text('Chủ trọ'), findsOneWidget);
      await tester.tap(find.text('Đổi mật khẩu'));
      expect(taps, 1);
    });

    testWidgets('đăng xuất phải xác nhận', (tester) async {
      var confirmed = 0;
      await open(tester, (c) => confirmLogout(c, roleLabel: 'kỹ thuật viên', onConfirm: () => confirmed++));
      expect(find.textContaining('tài khoản kỹ thuật viên?'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Hủy'));
      expect(confirmed, 0);
      await tapAndSettle(tester, server, find.text('Mở'));
      await tapAndSettle(tester, server, find.text('Đăng xuất'));
      expect(confirmed, 1);
    });

    group('đổi mật khẩu', () {
      Future<void> fill(WidgetTester tester, String old, String next, String confirm) async {
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), old);
        await tester.enterText(fields.at(1), next);
        await tester.enterText(fields.at(2), confirm);
        final submit = find.byWidgetPredicate((w) => w is ElevatedButton || w is FilledButton);
        await tapAndSettle(tester, server, submit.last);
      }

      testWidgets('kiểm tra thiếu, quá ngắn và không khớp trước khi gửi', (tester) async {
        await open(tester, showChangePasswordSheet);
        await fill(tester, '', '', '');
        expect(find.text('Vui lòng nhập đầy đủ thông tin'), findsOneWidget);
        await fill(tester, 'cu', '123', '123');
        expect(find.text('Mật khẩu mới phải có ít nhất 8 ký tự'), findsOneWidget);
        await fill(tester, 'cu', '12345678', '12345679');
        expect(find.text('Xác nhận mật khẩu không khớp'), findsOneWidget);
        expect(server.requests, isEmpty);
      });

      testWidgets('hợp lệ thì gửi và báo thành công', (tester) async {
        server.on('POST', '/api/v1/auth/change-password', null);
        await open(tester, showChangePasswordSheet);
        await fill(tester, 'matkhaucu', 'matkhaumoi', 'matkhaumoi');
        expect(server.requests.single.url.path, '/api/v1/auth/change-password');
        expect(find.text('Đổi mật khẩu thành công!'), findsOneWidget);
      });
    });

    group('sửa hồ sơ', () {
      const path = '/api/v1/users/profile';
      const profile = {'fullName': 'Trần Hà', 'phone': '0901234567', 'email': 'ha@vd.vn'};

      testWidgets('tải lỗi thì cho thử lại', (tester) async {
        server.fail('GET', path, 500);
        await open(tester, showProfileSheet);
        expect(find.text('Thử lại'), findsOneWidget);
      });

      testWidgets('điền sẵn hồ sơ và kiểm tra trước khi lưu', (tester) async {
        server.on('GET', path, profile);
        await open(tester, showProfileSheet);
        final fields = find.byType(TextField);
        final save = find.byWidgetPredicate((w) => w is ElevatedButton || w is FilledButton);
        expect(find.text('Trần Hà'), findsOneWidget);
        await tester.enterText(fields.at(1), '12');
        await tapAndSettle(tester, server, save.last);
        expect(find.text('Số điện thoại phải gồm 10–11 chữ số'), findsOneWidget);
        await tester.enterText(fields.at(0), ' ');
        await tapAndSettle(tester, server, save.last);
        expect(find.text('Vui lòng nhập họ và tên'), findsOneWidget);
        expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
      });
    });
  });
}
