import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_prefetch.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/presentation/screens/main_navigation_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/contract_detail_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_audit_log_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_contracts_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_dashboard_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_devices_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_invoices_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_maintenance_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_reports_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_rooms_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_technicians_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_tenants_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_utility_reading_screen.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_detail_screen.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_equipment_screen.dart';
import 'package:room_rental_mobile/presentation/screens/technician/technician_tasks_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_contract_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_home_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_invoices_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_maintenance_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_utility_reading_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _name = 'Nguyễn Văn A';

Map<String, dynamic> _page(List<Object> content, {int totalPages = 1}) =>
    {'content': content, 'page': 0, 'number': 0, 'size': 20, 'totalElements': content.length, 'totalPages': totalPages};

const _motel = {'id': 1, 'name': 'Khu A', 'address': 'HCM', 'totalFloors': 2};
const _room = {
  'id': 1, 'hashid': 'r1', 'motelId': 1, 'roomNumber': '101', 'floor': 1,
  'basePrice': 3000000, 'status': 'OCCUPIED', 'currentResidentsCount': 1,
};
const _contract = {
  'id': 7, 'contractCode': 'HD-7', 'tenantId': 'tenant-1', 'roomId': 1, 'motelId': 1,
  'primaryResidentUserId': 'u1', 'startDate': '2026-01-01', 'endDate': '2027-01-01',
  'rentPrice': 3000000, 'depositAmount': 3000000, 'depositStatus': 'PAID', 'status': 'ACTIVE',
  'roomNumber': '101', 'motelName': 'Khu A', 'primaryResidentFullName': _name,
};
const _invoice = {
  'id': 3, 'tenantId': 'tenant-1', 'contractId': 7, 'roomId': 1, 'roomNumber': '101',
  'billingMonth': '12/2026', 'totalAmount': 3500000, 'paidAmount': 0, 'status': 'PENDING',
};
const _service = {'id': 2, 'motelId': 1, 'name': 'Điện', 'chargeType': 'METERED', 'unit': 'kWh', 'basePrice': 3500};
const _resident = {'userId': 'u1', 'fullName': _name, 'phone': '0901234567'};
const _ticket = {
  'id': 9, 'motelId': 1, 'roomId': 1, 'roomNumber': '101', 'category': 'ELECTRICITY',
  'description': 'Hỏng đèn', 'status': 'OPEN', 'priority': 'MEDIUM',
};
const _device = {'id': 4, 'motelId': 1, 'name': 'Máy lạnh', 'totalQuantity': 1, 'availableQuantity': 1};

/// Dữ liệu cho từng API; null nếu test chưa biết API đó.
Object? _bodyFor(String path) {
  if (path == '/api/v1/reports/dashboard-summary') {
    return {
      'totalRooms': 1,
      'rentedRooms': 1,
      'recentInvoices': [
        {'invoiceId': 3, 'roomNumber': '101', 'residentName': _name, 'amount': 3500000, 'status': 'PENDING', 'billingMonth': '12/2026'},
      ],
    };
  }
  if (path == '/api/motels') return _page([_motel]);
  if (path == '/api/motels/1/rooms') return _page([_room]);
  if (path == '/api/motels/1/rooms/1' || path == '/api/motels/1/rooms/r1') return _room;
  if (path == '/api/motels/1/services') return [_service];
  if (path == '/api/motels/1/services/by-room/1' || path == '/api/motels/1/services/by-room/r1') return [_service];
  if (path == '/api/contracts/motels/1') return _page([_contract]);
  if (path == '/api/contracts/resident/u1') return [_contract];
  if (path == '/api/contracts/7/detail') return _contract;
  if (path == '/api/v1/invoices' || path == '/api/v1/invoices/me') return _page([_invoice]);
  if (path == '/api/v1/invoices/balances') return {'u1': 250000};
  if (path == '/api/residents/search') return _page([_resident]);
  if (path == '/api/residents') return _page([_resident], totalPages: 2);
  if (path == '/api/v1/meter-readings') return <Object>[];
  if (path == '/api/maintenance/my-tickets' ||
      path == '/api/maintenance/my-tasks' ||
      path == '/api/maintenance/motels/1/tickets') {
    return _page([_ticket]);
  }
  if (path == '/api/motels/1/devices') return _page([_device]);
  if (path == '/api/motels/1/devices/4/movement-logs' || path == '/api/motels/1/rooms/1/devices') return <Object>[];
  if (path == '/api/contracts/7/appendices') return _page([]);
  if (path == '/api/contracts/7/invoices') return <Object>[];
  if (path == '/api/v1/settlements/7') return {'contractId': 7, 'status': 'ACTIVE'};
  if (path == '/api/residents/u1/overview') {
    return {'profile': {..._resident, 'idCardNumber': '079090000000'}, 'contracts': <Object>[], 'invoices': <Object>[]};
  }
  if (path == '/api/v1/invoices/balance/u1') return 250000;
  if (path == '/api/v1/invoices/3') return _invoice;
  if (path == '/api/v1/payments/transactions') return _page([]);
  if (path == '/api/residents/history') return _page([]);
  if (path == '/api/technicians') return _page([{'userId': 't1', 'fullName': 'Thợ Tư', 'phone': '0977000111'}]);
  if (path == '/api/v1/users/profile') return {'id': 'u1', 'fullName': _name, 'phone': '0901234567'};
  if (path == '/api/v1/activity-logs') return _page([]);
  if (path.startsWith('/api/v1/reports/')) return <String, Object>{};
  return null;
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

class _Server {
  bool online = true;

  /// Trả 401 cho các đường dẫn này (hết phiên giữa chừng).
  String? expiredAt;

  /// Mọi GET app đã gửi, kể cả lúc mất mạng.
  final gets = <Uri>[];
  final unknown = <String>[];

  late final client = MockClient((req) async {
    gets.add(req.url);
    if (!online) throw const SocketException('Network is unreachable');
    if (req.url.path == expiredAt) return _json({'code': 'UNAUTHORIZED'}, 401);
    final body = _bodyFor(req.url.path);
    if (body == null) {
      unknown.add(req.url.path);
      return _json({'code': 'NOT_FOUND'}, 404);
    }
    return _json({'data': body});
  });

  Set<String> get paths => gets.map((u) => u.path).toSet();

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(f, () => client);
}

Future<void> _login(String userId) =>
    ApiClient.setSession(accessToken: 'token-$userId', tenantId: 'tenant-1', userId: userId);

String _key(Uri uri) => OfflineCache.keyFor(uri, userId: 'u1', tenantId: 'tenant-1')!;

void main() {
  late MemoryOfflineStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = MemoryOfflineStore();
    await OfflineCache.useStore(store);
    // Đăng xuất để mỗi test là một phiên mới (không bị giãn cách tải sẵn của test trước).
    await ApiClient.logout();
    await _login('u1');
  });

  tearDown(() => OfflineCache.useStore(null));

  group('phiên đăng nhập và bản lưu', () {
    test('401 giữ bản lưu, đăng nhập lại cùng tài khoản vẫn xem offline được', () async {
      final s = _Server();
      await s.use(() => ApiClient.get('/api/motels'));
      OfflineStatus.showingCache(DateTime.now());
      s.expiredAt = '/api/contracts/active';
      await expectLater(
        s.use(() => ApiClient.get('/api/contracts/active')),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', ApiMessages.sessionExpired)),
      );
      expect(ApiClient.accessToken, isNull);
      expect(OfflineStatus.savedAt.value, isNull, reason: 'về trang đăng nhập thì không còn banner');
      expect(await store.index(), hasLength(1));

      await _login('u1');
      s.online = false;
      expect(await s.use(() => ApiClient.get('/api/motels')), isNotNull);
    });

    test('tài khoản khác đăng nhập thì xóa bản lưu', () async {
      final s = _Server();
      await s.use(() => ApiClient.get('/api/motels'));
      await _login('u2');
      expect(await store.index(), isEmpty);
    });

    test('tự đăng xuất thì xóa bản lưu', () async {
      final s = _Server();
      await s.use(() => ApiClient.get('/api/motels'));
      await ApiClient.logout();
      expect(await store.index(), isEmpty);
    });

    test('request chậm trả về sau khi đổi tài khoản thì không ghi lại', () async {
      final s = _Server();
      final release = Completer<http.Response>();
      final slow = MockClient((_) => release.future);
      final pending = http.runWithClient(() => ApiClient.get('/api/motels'), () => slow);
      await _login('u2');
      release.complete(_json({'data': _page([_motel])}));
      await pending;
      expect(await store.index(), isEmpty);
      expect(s.gets, isEmpty);
    });
  });

  group('tải sẵn', () {
    Future<void> prefetch(_Server s, [UserRole role = UserRole.manager]) => s.use(() => OfflinePrefetch.run(role));

    test('tải trọn vẹn thì lần sau trong 10 phút không tải lại', () async {
      final s = _Server();
      await prefetch(s);
      expect(s.unknown, isEmpty);
      expect(s.gets.where((u) => u.path == '/api/residents').map((u) => u.queryParameters['page']), ['0', '1']);
      s.gets.clear();
      await prefetch(s);
      expect(s.gets, isEmpty);
    });

    test('đăng xuất rồi đăng nhập lại thì tải lại', () async {
      final s = _Server();
      await prefetch(s);
      await ApiClient.logout();
      await _login('u1');
      s.gets.clear();
      await prefetch(s);
      expect(s.gets, isNotEmpty);
    });

    test('mất mạng giữa chừng thì dừng, không bật banner, lần sau tải ngay', () async {
      final s = _Server()..online = false;
      await prefetch(s);
      expect(s.gets, hasLength(1));
      expect(OfflineStatus.savedAt.value, isNull);

      s
        ..online = true
        ..gets.clear();
      await prefetch(s);
      expect(s.paths, contains('/api/v1/meter-readings'));
    });

    test('mất mạng nhưng đã có bản lưu vẫn nhận ra và dừng', () async {
      final s = _Server();
      await s.use(() => ApiClient.get('/api/v1/reports/dashboard-summary'));
      s
        ..online = false
        ..gets.clear();
      await prefetch(s);
      expect(s.gets, hasLength(1));
      expect(OfflineStatus.savedAt.value, isNull);
    });

    test('hết phiên giữa chừng thì dừng, đăng nhập lại tải ngay', () async {
      final s = _Server()..expiredAt = '/api/motels';
      await prefetch(s);
      expect(s.gets.map((u) => u.path), ['/api/v1/reports/dashboard-summary', '/api/motels']);

      await _login('u1');
      s
        ..expiredAt = null
        ..gets.clear();
      await prefetch(s);
      expect(s.paths, contains('/api/v1/meter-readings'));
    });

    test('chưa đăng nhập thì không gửi gì', () async {
      await ApiClient.logout();
      final s = _Server();
      await prefetch(s);
      expect(s.gets, isEmpty);
    });
  });

  group('banner', () {
    Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('request bắt đầu trước khi trả bản lưu không tắt banner, request sau thì tắt', () async {
      final s = _Server();
      await s.use(() => ApiClient.get('/api/motels'));

      final release = Completer<http.Response>();
      final slow = MockClient((_) => release.future);
      final old = http.runWithClient(() => ApiClient.get('/api/motels/1/rooms'), () => slow);
      await tick();

      s.online = false;
      await s.use(() => ApiClient.get('/api/motels'));
      expect(OfflineStatus.savedAt.value, isNotNull);

      release.complete(_json({'data': _page([_room])}));
      await old;
      expect(OfflineStatus.savedAt.value, isNotNull);

      await tick();
      s.online = true;
      await s.use(() => ApiClient.get('/api/motels'));
      expect(OfflineStatus.savedAt.value, isNull);
    });

    test('request chạy ngầm không bật, không tắt banner', () async {
      final s = _Server();
      await s.use(() => ApiClient.get('/api/motels'));

      s.online = false;
      final quiet = OfflineQuiet();
      await quiet.run(() => s.use(() => ApiClient.get('/api/motels')));
      expect(quiet.wentOffline, isTrue);
      expect(OfflineStatus.savedAt.value, isNull);

      await s.use(() => ApiClient.get('/api/motels'));
      final shown = OfflineStatus.savedAt.value;
      await tick();
      s.online = true;
      await OfflineQuiet().run(() => s.use(() => ApiClient.get('/api/motels')));
      expect(OfflineStatus.savedAt.value, shown);
    });
  });

  group('không lưu / lọc bớt', () {
    String? keyOf(String url) => OfflineCache.keyFor(Uri.parse('http://x$url'), userId: 'u', tenantId: 't');

    test('VietQR, khuôn mặt và tìm khách theo chữ không được lưu', () {
      expect(keyOf('/api/v1/invoices/3/payment-info'), isNull);
      expect(keyOf('/api/faces/u1'), isNull);
      expect(keyOf('/api/residents/search?q=079090000000&status=ALL'), isNull);
      expect(keyOf('/api/residents/history?q=079090000000'), isNull);
      expect(keyOf('/api/residents/search?q=&status=ALL'), isNotNull);
      expect(keyOf('/api/residents/history?q='), isNotNull);
    });

    test('nhật ký thao tác được lưu nhưng che số CCCD, giữ số điện thoại', () {
      expect(keyOf('/api/v1/activity-logs?page=0'), isNotNull);
      final out = OfflineCache.sanitize({'oldValue': 'CCCD 079090000000', 'newValue': 'SĐT 0901234567'}) as Map;
      expect(out['oldValue'], isNot(contains('079090000000')));
      expect(out['newValue'], 'SĐT 0901234567');
    });

    test('bỏ ảnh nhúng khỏi danh sách và mọi khóa nhắc tới CCCD', () {
      final out = OfflineCache.sanitize({
        'images': ['data:image/png;base64,AAAA', 'https://x/a.jpg', 'B' * 2000, null],
        'primaryResidentIdCardNumber': '079090000000',
        'primaryResidentIdCardFrontUrl': 'https://x/f.jpg',
        'soCCCD': '079090000000',
        'avatar': 'data:image/png;base64,AAAA',
      }) as Map;
      expect(out['images'], ['https://x/a.jpg', null]);
      expect(out['primaryResidentIdCardNumber'], isNull);
      expect(out['primaryResidentIdCardFrontUrl'], isNull);
      expect(out['soCCCD'], isNull);
      expect(out['avatar'], isNull);
    });
  });

  group('tải sẵn khớp khóa với màn hình', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void bigView(WidgetTester tester) {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
    }

    /// Tải sẵn khi có mạng, ngắt mạng rồi mở màn hình lần đầu: mọi GET phải có bản lưu.
    Future<void> check(
      WidgetTester tester, {
      required UserRole role,
      required Widget screen,
      required Set<String> paths,
      required Finder shows,
    }) async {
      bigView(tester);
      final s = _Server();
      await tester.runAsync(() => s.use(() => OfflinePrefetch.run(role)));
      expect(s.unknown, isEmpty);
      s
        ..online = false
        ..gets.clear();

      await s.use(() async {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
        await settle(tester);
      });

      expect(s.paths, paths);
      final saved = (await store.index()).keys.toSet();
      final missing = {for (final u in s.gets) if (!saved.contains(_key(u))) u.path};
      expect(missing, isEmpty);
      expect(find.textContaining(ApiMessages.noOfflineData), findsNothing);
      expect(shows, findsWidgets);
    }

    testWidgets('chủ trọ: tổng quan', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: ManagerDashboardScreen(onNavigate: (_) {}),
          paths: {'/api/v1/reports/dashboard-summary'},
          shows: find.textContaining('101'));
    });

    testWidgets('chủ trọ: phòng', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerRoomsScreen(),
          paths: {'/api/motels', '/api/motels/1/rooms'},
          shows: find.textContaining('101'));
    });

    testWidgets('chủ trọ: hợp đồng', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerContractsScreen(),
          paths: {'/api/motels', '/api/motels/1/rooms', '/api/residents', '/api/contracts/motels/1'},
          shows: find.textContaining(_name));
    });

    testWidgets('chủ trọ: hóa đơn', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerInvoicesScreen(),
          paths: {'/api/motels', '/api/v1/invoices'},
          shows: find.textContaining('101'));
    });

    testWidgets('chủ trọ: khách thuê', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerTenantsScreen(),
          paths: {'/api/residents/search', '/api/v1/invoices/balances'},
          shows: find.textContaining(_name));
    });

    testWidgets('chủ trọ: chỉ số điện nước', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerUtilityReadingScreen(),
          paths: {
            '/api/motels',
            '/api/motels/1/rooms',
            '/api/motels/1/services',
            '/api/v1/meter-readings',
            '/api/motels/1/services/by-room/r1',
          },
          // Bộ lọc mặc định là "Chờ duyệt" nên không có thẻ phòng; số đếm cho thấy phòng đã tải.
          shows: find.text('Chưa ghi (1)'));
    });

    testWidgets('khách thuê: trang chủ', (tester) async {
      await check(tester,
          role: UserRole.tenant,
          screen: TenantHomeScreen(onNavigateTab: (_) {}),
          paths: {'/api/contracts/resident/u1', '/api/contracts/7/detail', '/api/v1/invoices/me'},
          shows: find.textContaining('101'));
    });

    testWidgets('khách thuê: hợp đồng', (tester) async {
      await check(tester,
          role: UserRole.tenant,
          screen: const TenantContractScreen(),
          paths: {'/api/contracts/resident/u1', '/api/contracts/7/detail'},
          shows: find.textContaining('101'));
    });

    testWidgets('khách thuê: hóa đơn', (tester) async {
      await check(tester,
          role: UserRole.tenant,
          screen: const TenantInvoicesScreen(),
          paths: {'/api/v1/invoices/me'},
          shows: find.textContaining('101'));
    });

    testWidgets('khách thuê: chỉ số điện nước', (tester) async {
      await check(tester,
          role: UserRole.tenant,
          screen: const TenantUtilityReadingScreen(),
          paths: {
            '/api/contracts/resident/u1',
            '/api/contracts/7/detail',
            '/api/motels/1/services/by-room/1',
            '/api/v1/meter-readings',
          },
          shows: find.textContaining('101'));
    });

    testWidgets('khách thuê: sự cố', (tester) async {
      await check(tester,
          role: UserRole.tenant,
          screen: const TenantMaintenanceScreen(),
          paths: {'/api/maintenance/my-tickets', '/api/contracts/resident/u1', '/api/contracts/7/detail'},
          shows: find.textContaining('101'));
    });

    testWidgets('chủ trọ: bảo trì', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerMaintenanceScreen(),
          paths: {'/api/motels', '/api/maintenance/motels/1/tickets'},
          shows: find.textContaining('101'));
    });

    testWidgets('chủ trọ: chi tiết hợp đồng', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ContractDetailScreen(contractId: 7),
          paths: {
            '/api/contracts/7/detail',
            '/api/contracts/7/appendices',
            '/api/contracts/7/invoices',
            '/api/v1/settlements/7',
          },
          shows: find.textContaining('101'));
    });

    testWidgets('chủ trọ: hồ sơ khách thuê', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const TenantDetailScreen(residentId: 'u1', initialName: ''),
          paths: {'/api/residents/u1/overview', '/api/v1/invoices/balance/u1'},
          shows: find.textContaining(_name));
    });

    testWidgets('chủ trọ: kỹ thuật viên', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerTechniciansScreen(),
          paths: {'/api/technicians', '/api/motels'},
          shows: find.textContaining('Thợ Tư'));
    });

    testWidgets('chủ trọ: báo cáo', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerReportsScreen(),
          paths: {'/api/motels', '/api/v1/reports/revenue'},
          shows: find.textContaining('Khu A'));
    });

    testWidgets('chủ trọ: nhật ký thao tác', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerAuditLogScreen(),
          paths: {'/api/v1/activity-logs'},
          shows: find.byType(ManagerAuditLogScreen));
    });

    testWidgets('chủ trọ: thiết bị', (tester) async {
      await check(tester,
          role: UserRole.manager,
          screen: const ManagerDevicesScreen(),
          paths: {'/api/motels', '/api/motels/1/devices'},
          shows: find.textContaining('Máy lạnh'));
    });

    testWidgets('kỹ thuật viên: việc được giao', (tester) async {
      await check(tester,
          role: UserRole.technician,
          screen: const TechnicianTasksScreen(),
          paths: {'/api/maintenance/my-tasks'},
          shows: find.textContaining('101'));
    });

    testWidgets('kỹ thuật viên: thiết bị', (tester) async {
      await check(tester,
          role: UserRole.technician,
          screen: const TechnicianEquipmentScreen(),
          paths: {'/api/maintenance/my-tasks', '/api/motels/1/devices'},
          shows: find.textContaining('Máy lạnh'));
    });

    testWidgets('banner tắt (có mạng lại) thì tải sẵn lần nữa', (tester) async {
      bigView(tester);
      final s = _Server()..online = false;
      await s.use(() async {
        await tester.pumpWidget(const MaterialApp(home: MainNavigationScreen(initialRole: UserRole.tenant)));
        await settle(tester);
        expect(s.paths, isNot(contains('/api/v1/meter-readings')));

        s.online = true;
        OfflineStatus.showingCache(DateTime.now());
        OfflineStatus.backOnline();
        await settle(tester);
        expect(s.paths, contains('/api/v1/meter-readings'));
      });

      // Đã tháo màn hình thì không còn lắng nghe.
      await tester.pumpWidget(const SizedBox());
      await ApiClient.logout();
      await _login('u1');
      s.gets.clear();
      await s.use(() async {
        OfflineStatus.showingCache(DateTime.now());
        OfflineStatus.backOnline();
        await settle(tester);
      });
      expect(s.gets, isEmpty);
    });
  });
}
