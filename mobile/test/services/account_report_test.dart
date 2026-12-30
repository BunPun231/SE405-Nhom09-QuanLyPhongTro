import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/services/admin_service.dart';
import 'package:room_rental_mobile/core/services/auth_service.dart';
import 'package:room_rental_mobile/core/services/report_service.dart';
import 'package:room_rental_mobile/core/services/technician_service.dart';
import 'package:room_rental_mobile/core/services/user_service.dart';
import 'package:room_rental_mobile/core/session/user_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_server.dart';

Map<String, dynamic> _page(List<Object> content) =>
    {'content': content, 'totalElements': content.length, 'totalPages': 1, 'size': 20, 'number': 0};

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('đăng nhập', () {
    final auth = {'accessToken': 'a', 'userId': 'u2', 'tenantId': 't2', 'role': 'MANAGER', 'fullName': 'Chủ'};

    test('thành công thì lưu phiên', () async {
      server.on('POST', '/api/public/auth/login', auth);
      final result = await server.run(() => AuthService.login('0900000001', 'matkhau'));
      expect(result.fullName, 'Chủ');
      expect(server.lastBody, {'identity': '0900000001', 'password': 'matkhau'});
      expect(ApiClient.userId, 'u2');
      expect(ApiClient.tenantId, 't2');
    });

    test('sai vai trò thì từ chối, giữ phiên cũ', () async {
      server.on('POST', '/api/public/auth/login', {...auth, 'role': 'RESIDENT'});
      await expectLater(
        server.run(() => AuthService.login('x', 'y', roles: {'MANAGER', 'ADMIN'})),
        throwsA(isA<ApiException>()),
      );
      expect(ApiClient.userId, 'user-1');
    });

    test('vai trò được so không phân biệt hoa thường', () async {
      server.on('POST', '/api/public/auth/login', {...auth, 'role': 'manager'});
      await server.run(() => AuthService.login('x', 'y', roles: {'MANAGER'}));
      expect(ApiClient.userId, 'u2');
    });

    test('sai mật khẩu trả lỗi 401 bằng tiếng Việt', () async {
      server.fail('POST', '/api/public/auth/login', 401, code: 'INVALID_CREDENTIALS', message: 'Invalid credentials');
      await expectLater(
        server.run(() => AuthService.login('x', 'y')),
        throwsA(predicate((e) => '$e' == 'Số điện thoại/email hoặc mật khẩu không đúng.')),
      );
    });

    test('đăng ký bỏ email khi không nhập', () async {
      server.on('POST', '/api/public/auth/register', null);
      await server.run(() => AuthService.register(tenantName: 'Trọ A', phone: '09', fullName: 'B', password: 'c'));
      expect(server.lastBody.containsKey('email'), isFalse);
      await server.run(() =>
          AuthService.register(tenantName: 'Trọ A', phone: '09', fullName: 'B', password: 'c', email: 'b@a.vn'));
      expect(server.lastBody['email'], 'b@a.vn');
    });

    test('quên mật khẩu đi qua ba bước', () async {
      for (final p in ['forgot-password', 'verify-otp', 'reset-password', 'change-password']) {
        server.on('POST', '/api/v1/auth/$p', null);
      }
      await server.run(() => AuthService.forgotPassword('a@b.vn'));
      expect(server.lastBody, {'identity': 'a@b.vn'});
      await server.run(() => AuthService.verifyOtp(identity: 'a@b.vn', otp: '123456'));
      expect(server.lastBody['otp'], '123456');
      await server.run(() =>
          AuthService.resetPassword(identity: 'a@b.vn', otp: '123456', newPassword: 'n', confirmPassword: 'n'));
      expect(server.lastBody.keys, containsAll(['identity', 'otp', 'newPassword', 'confirmPassword']));
      await server.run(() => AuthService.changePassword(oldPassword: 'o', newPassword: 'n', confirmPassword: 'n'));
      expect(server.lastBody['oldPassword'], 'o');
    });

    test('trạng thái hướng dẫn ban đầu', () async {
      server.on('GET', '/api/v1/users/onboarding-status', {'hasMotel': true, 'currentStep': 2});
      server.on('PUT', '/api/v1/users/onboarding-complete', null);
      final s = await server.run(AuthService.getOnboardingStatus);
      expect(s.hasMotel, isTrue);
      expect(s.hasRooms, isFalse);
      expect(s.currentStep, 2);
      await server.run(AuthService.completeOnboarding);
      expect(server.last.method, 'PUT');
    });
  });

  group('hồ sơ cá nhân', () {
    test('đọc hồ sơ', () async {
      server.on('GET', '/api/v1/users/profile', {'id': 1, 'fullName': 'An', 'createdAt': '2026-01-01T00:00:00'});
      final p = await server.run(UserService.getProfile);
      expect(p.id, '1');
      expect(p.createdAt, DateTime(2026));
      expect(p.lastLoginAt, isNull);
    });

    test('cập nhật thì tên mới hiện ngay và được lưu', () async {
      server.on('PUT', '/api/v1/users/profile', {'fullName': 'Tên Mới'});
      await server.run(() => UserService.updateProfile(fullName: 'Tên Mới', email: '', phone: ''));
      expect(server.lastBody, {'fullName': 'Tên Mới'});
      expect(UserSession.displayName.value, 'Tên Mới');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('user_fullname'), 'Tên Mới');
    });
  });

  group('kỹ thuật viên', () {
    test('đọc userId hoặc id, khóa theo trạng thái', () {
      expect(TechnicianResult.fromJson({'id': 'x'}).userId, 'x');
      expect(TechnicianResult.fromJson({'userId': 'y', 'id': 'x'}).userId, 'y');
      expect(TechnicianResult.fromJson({'status': 'LOCKED'}).locked, isTrue);
      expect(TechnicianResult.fromJson({}).available, isTrue);
      expect(TechnicianResult.fromJson({'assignedMotelIds': [1, 2.0]}).assignedMotelIds, [1, 2]);
    });

    test('tạo, khóa và đặt lại mật khẩu', () async {
      server.on('GET', '/api/technicians', _page([]));
      server.on('POST', '/api/technicians', {'userId': 'k'});
      server.on('POST', '/api/technicians/k/lock', null);
      server.on('POST', '/api/technicians/k/reset-password', null);
      expect((await server.run(TechnicianService.list)).content, isEmpty);
      await server.run(() => TechnicianService.create(phone: '09', fullName: 'Thợ', email: ''));
      expect(server.lastBody, {'phone': '09', 'fullName': 'Thợ', 'expertise': [], 'assignedMotelIds': []});
      await server.run(() => TechnicianService.lock('k', reason: 'nghỉ'));
      expect(server.lastBody, {'reason': 'nghỉ'});
      await server.run(() => TechnicianService.resetPassword('k'));
      expect(server.last.url.path, '/api/technicians/k/reset-password');
    });
  });

  group('quản trị', () {
    test('lọc chủ trọ, bỏ tham số rỗng', () async {
      server.on('GET', '/api/v1/admin/managers', _page([
        {'id': 1, 'status': 'LOCKED'}
      ]));
      final page = await server.run(() => AdminService.getManagers(search: '', status: ''));
      expect(page.content.single.locked, isTrue);
      expect(server.lastQuery, {'page': '0', 'size': '20'});
      await server.run(() => AdminService.getManagers(search: 'an', status: 'ACTIVE'));
      expect(server.lastQuery['search'], 'an');
      expect(server.lastQuery['status'], 'ACTIVE');
    });

    test('mở khóa không gửi lý do', () async {
      server.on('PATCH', '/api/v1/admin/managers/1/status', null);
      await server.run(() => AdminService.updateStatus('1', lock: true, reason: 'nợ phí'));
      expect(server.lastBody, {'status': 'LOCKED', 'lockReason': 'nợ phí'});
      await server.run(() => AdminService.updateStatus('1', lock: false, reason: 'thừa'));
      expect(server.lastBody, {'status': 'ACTIVE'});
    });
  });

  group('báo cáo', () {
    test('tổng quan đọc hoạt động và hóa đơn gần đây', () async {
      server.on('GET', '/api/v1/reports/dashboard-summary', {
        'totalRooms': 10,
        'occupancyRate': 40,
        'recentActivities': [
          {'action': 'CREATE', 'description': 'd'}
        ],
        'recentInvoices': [
          {'invoiceId': 3, 'amount': 100}
        ],
      });
      final s = await server.run(ReportService.getDashboardSummary);
      expect(s!.totalRooms, 10);
      expect(s.occupancyRate, 40.0);
      expect(s.pendingDebt, 0);
      expect(s.recentActivities.single.action, 'CREATE');
      expect(s.recentInvoices.single.amount, 100.0);
    });

    test('không có dữ liệu thì trả null', () async {
      server.on('GET', '/api/v1/reports/dashboard-summary', null);
      expect(await server.run(ReportService.getDashboardSummary), isNull);
    });

    test('doanh thu, lấp đầy và công nợ gửi mã khu', () async {
      for (final p in ['revenue', 'occupancy', 'debt']) {
        server.on('GET', '/api/v1/reports/$p', {'ok': p});
      }
      expect((await server.run(() => ReportService.getRevenue(2, 2026)))!['ok'], 'revenue');
      expect(server.lastQuery, {'motelId': '2', 'year': '2026'});
      await server.run(() => ReportService.getOccupancy(2));
      expect(server.lastQuery, {'motelId': '2'});
      await server.run(() => ReportService.getDebt(2));
      expect(server.lastQuery['sort'], 'days');
    });

    test('nhật ký thao tác và hoạt động', () async {
      server.on('GET', '/api/v1/audit-logs', _page([
        {'id': 1, 'action': 'LOGIN'}
      ]));
      server.on('GET', '/api/v1/activity-logs', _page([]));
      expect((await server.run(AuditService.list)).content.single.action, 'LOGIN');
      expect((await server.run(AuditService.listActivity)).content, isEmpty);
    });
  });
}
