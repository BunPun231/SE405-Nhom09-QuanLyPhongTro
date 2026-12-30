import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/core/offline/offline_writes.dart';
import 'package:room_rental_mobile/core/offline/outbox.dart';
import 'package:room_rental_mobile/core/offline/outbox_runner.dart';
import 'package:room_rental_mobile/core/offline/outbox_store.dart';
import 'package:room_rental_mobile/core/services/meter_reading_service.dart';
import 'package:room_rental_mobile/presentation/screens/auth/login_screen.dart';
import 'package:room_rental_mobile/presentation/screens/main_navigation_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/meter/meter_submit_screen.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_maintenance_screen.dart';
import 'package:room_rental_mobile/presentation/widgets/mobile_header.dart';
import 'package:room_rental_mobile/presentation/widgets/mobile_menu_drawer.dart';
import 'package:room_rental_mobile/presentation/widgets/outbox_strip.dart';
import 'package:room_rental_mobile/presentation/widgets/session_expired_strip.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _reading = {
  'id': 1, 'roomId': 1, 'serviceId': 2, 'serviceName': 'Điện', 'billingMonth': '2026-12-01',
  'oldReading': 50, 'newReading': 100, 'status': 'PENDING',
};
const _ticket = {'id': 9, 'roomId': 1, 'roomNumber': '101', 'category': 'ELECTRICITY', 'status': 'OPEN'};
const _contract = {
  'id': 7, 'contractCode': 'HD-7', 'tenantId': 'tenant-1', 'roomId': 1, 'motelId': 1,
  'primaryResidentUserId': 'u1', 'startDate': '2026-01-01', 'endDate': '2027-01-01',
  'rentPrice': 3000000, 'depositAmount': 3000000, 'status': 'ACTIVE', 'roomNumber': '101',
};
const _ticketPath = '/api/maintenance/tickets';
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

class _Server {
  bool online = true;

  /// Token đã hết hạn: mọi request đều bị trả 401.
  bool expired = false;

  /// Mọi POST app đã gửi, kể cả lúc mất mạng.
  final posts = <http.Request>[];
  final gets = <String>[];

  /// Trả lời riêng cho một POST; null thì trả thành công.
  FutureOr<http.Response?> Function(http.Request req)? onPost;

  late final client = MockClient((req) async {
    if (req.method == 'POST') {
      posts.add(req);
      if (!online) throw const SocketException('Network is unreachable');
      if (expired) return _json({'code': 'UNAUTHORIZED'}, 401);
      final custom = await onPost?.call(req);
      if (custom != null) return custom;
      return _json({'data': req.url.path == _ticketPath ? _ticket : _reading});
    }
    gets.add(req.url.path);
    if (!online) throw const SocketException('Network is unreachable');
    if (expired) return _json({'code': 'UNAUTHORIZED'}, 401);
    final path = req.url.path;
    if (path == '/api/contracts/resident/u1') return _json({'data': [_contract]});
    if (path == '/api/maintenance/my-tickets') {
      return _json({'data': {'content': <Object>[], 'page': 0, 'size': 50, 'totalElements': 0, 'totalPages': 0}});
    }
    return _json({'code': 'NOT_FOUND'}, 404);
  });

  /// Chỉ số mới của từng lần gửi, theo thứ tự máy chủ nhận.
  List<num> get values => [for (final p in posts) jsonDecode(p.body)['newReading'] as num];

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(f, () => client);
}

/// Đĩa đầy: không lưu được gì.
class _BrokenStore extends MemoryOutboxStore {
  @override
  Future<void> add(OutboxItem item, List<OutboxFile> files) async => throw const FileSystemException('Đĩa đầy');
}

Future<void> _login(String userId) =>
    ApiClient.setSession(accessToken: 'token-$userId', tenantId: 'tenant-1', userId: userId);

Future<MeterReading?> _submit(double value, {int serviceId = 2}) => OfflineWrites.submitMeter(
      roomId: 1,
      roomLabel: '101',
      serviceId: serviceId,
      serviceName: 'Điện',
      unit: 'kWh',
      billingMonth: '2026-12-01',
      newReading: value,
      base64Image: _png,
      mimeType: 'image/png',
    );

String _field(http.Request req, String name) =>
    RegExp('name="$name"\r\n\r\n([^\r]*)').firstMatch(utf8.decode(req.bodyBytes, allowMalformed: true))!.group(1)!;

Matcher get _networkError => throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'isNetworkError', true));

void main() {
  late MemoryOutboxStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineCache.useStore(MemoryOfflineStore());
    await ApiClient.logout();
    store = MemoryOutboxStore();
    await Outbox.useStore(store);
    await _login('u1');
    OfflineStatus.backOnline();
    OfflineWrites.registerSenders();
  });

  tearDown(() async {
    await Outbox.useStore(null);
    await OfflineCache.useStore(null);
  });

  /// Lưu một chỉ số vào hàng đợi (mất mạng) rồi bật mạng lại.
  Future<void> queue(_Server s, double value, {int serviceId = 2}) async {
    s.online = false;
    expect(await s.use(() => _submit(value, serviceId: serviceId)), isNull);
    s.online = true;
  }

  group('ghi khi mất mạng', () {
    test('lỗi mạng thì lưu lại, có mạng thì gửi đúng nội dung và báo đã gửi', () async {
      final s = _Server();
      final sent = <OutboxItem>[];
      final sub = Outbox.sent.listen(sent.add);
      addTearDown(sub.cancel);

      await queue(s, 100);
      expect(Outbox.items.value.single.title, 'Điện phòng 101, tháng 12/2026: 100 kWh');
      final first = s.posts.single.body;

      expect(await s.use(Outbox.flush), FlushResult.done);
      expect(s.posts.last.body, first);
      expect(Outbox.items.value, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(sent.single.kind, 'meter');
    });

    test('đã biết đang offline thì lưu ngay, không gửi request', () async {
      final s = _Server();
      OfflineStatus.showingCache(DateTime.now());
      expect(await s.use(() => _submit(100)), isNull);
      expect(s.posts, isEmpty);
      expect(await store.list(), hasLength(1));
    });

    test('phiếu sự cố gửi lại giữ nguyên mã, tên ảnh và nội dung ảnh', () async {
      final s = _Server()..online = false;
      final photo = XFile.fromData(Uint8List.fromList(utf8.encode('ANH-GIA-123')), path: 'su_co.jpg');
      final result = await s.use(() => OfflineWrites.createTicket(
            roomId: 1, description: 'Hỏng đèn', category: 'ELECTRICITY', priority: 'HIGH', photos: [photo]));
      expect(result, isNull);
      expect(Outbox.items.value.single.title, 'Báo sự cố: Điện');

      s.online = true;
      expect(await s.use(Outbox.flush), FlushResult.done);
      expect(s.posts, hasLength(2));
      final id = _field(s.posts.first, 'clientRequestId');
      expect(id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(_field(s.posts.last, 'clientRequestId'), id);
      final body = utf8.decode(s.posts.last.bodyBytes, allowMalformed: true);
      expect(body, contains('filename="su_co.jpg"'));
      expect(body, contains('ANH-GIA-123'));
      expect(_field(s.posts.last, 'priority'), 'HIGH');
    });

    test('lỗi máy chủ khi gửi trực tiếp thì không xếp hàng', () async {
      final s = _Server()..onPost = (_) => _json({'message': 'Chỉ số mới không được nhỏ hơn chỉ số cũ'}, 400);
      await expectLater(s.use(() => _submit(1)), throwsA(isA<ApiException>()));
      expect(await store.list(), isEmpty);
    });

    test('không lưu được thì người gọi nhận lỗi mạng', () async {
      await Outbox.useStore(_BrokenStore());
      final s = _Server()..online = false;
      await expectLater(s.use(() => _submit(100)), _networkError);
      OfflineStatus.showingCache(DateTime.now());
      await expectLater(s.use(() => _submit(100)), _networkError);
      expect(Outbox.items.value, isEmpty);
    });
  });

  group('kết quả từng mục', () {
    test('400: đánh dấu lỗi kèm câu của máy chủ, mục sau vẫn được gửi', () async {
      final s = _Server();
      await queue(s, 100, serviceId: 2);
      await queue(s, 200, serviceId: 3);
      s.onPost = (req) =>
          jsonDecode(req.body)['serviceId'] == 2 ? _json({'message': 'Phòng đã có chỉ số được duyệt'}, 400) : null;
      expect(await s.use(Outbox.flush), FlushResult.done);
      final left = Outbox.items.value.single;
      expect(left.failed, isTrue);
      expect(left.error, 'Phòng đã có chỉ số được duyệt');
    });

    test('503: dừng cả lượt, không tính lần thử', () async {
      final s = _Server();
      await queue(s, 100, serviceId: 2);
      await queue(s, 200, serviceId: 3);
      s
        ..posts.clear()
        ..onPost = (_) => _json({}, 503);
      expect(await s.use(Outbox.flush), FlushResult.retryLater);
      expect(s.posts, hasLength(1));
      expect(Outbox.items.value.map((i) => i.attempts), [0, 0]);
      expect(Outbox.items.value.any((i) => i.failed), isFalse);
    });

    test('401: giữ nguyên mục', () async {
      final s = _Server();
      await queue(s, 100);
      s.onPost = (_) => _json({'code': 'UNAUTHORIZED'}, 401);
      expect(await s.use(Outbox.flush), FlushResult.idle);
      expect(ApiClient.accessToken, isNull);
      // Việc dọn phiên chạy tiếp sau khi request báo lỗi.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(Outbox.items.value, isEmpty);
      final kept = (await store.list()).single;
      expect((kept.failed, kept.attempts), (false, 0));
    });

    test('500 mười lần thì đánh dấu lỗi, bấm thử lại thì gửi được', () async {
      final s = _Server();
      await queue(s, 100);
      s.onPost = (_) => _json({}, 500);
      for (var i = 0; i < Outbox.maxAttempts - 1; i++) {
        expect(await s.use(Outbox.flush), FlushResult.retryLater);
      }
      expect(Outbox.items.value.single.failed, isFalse);
      await s.use(Outbox.flush);
      final item = Outbox.items.value.single;
      expect((item.failed, item.attempts), (true, Outbox.maxAttempts));
      expect(item.error, ApiMessages.forStatus(500));
      expect(await s.use(Outbox.flush), FlushResult.idle);

      s.onPost = null;
      await Outbox.retry(item.id);
      expect(Outbox.items.value.single.attempts, 0);
      expect(await s.use(Outbox.flush), FlushResult.done);
      expect(Outbox.items.value, isEmpty);
    });

    test('hai lượt gửi cùng lúc chỉ gửi mỗi mục một lần', () async {
      final s = _Server();
      await queue(s, 100, serviceId: 2);
      await queue(s, 200, serviceId: 3);
      s.posts.clear();
      await s.use(() => Future.wait([Outbox.flush(), Outbox.flush()]));
      expect(s.values, [100, 200]);
    });
  });

  group('giá trị cũ không đè giá trị mới', () {
    test('cùng phòng, dịch vụ, kỳ: chỉ gửi số mới nhất', () async {
      final s = _Server();
      await queue(s, 100);
      await queue(s, 120);
      s.posts.clear();
      await s.use(Outbox.flush);
      expect(s.values, [120]);
    });

    test('gửi trực tiếp thành công thì bỏ mục cũ đang chờ', () async {
      final s = _Server();
      await queue(s, 100);
      expect(await s.use(() => _submit(130)), isNotNull);
      expect(await store.list(), isEmpty);
    });

    test('gửi trực tiếp khi mục cũ đang được gửi thì số mới đến máy chủ sau cùng', () async {
      final s = _Server();
      await queue(s, 100);
      s.posts.clear();
      final release = Completer<void>();
      s.onPost = (req) async {
        if (jsonDecode(req.body)['newReading'] == 100) await release.future;
        return null;
      };
      await s.use(() async {
        final flushing = Outbox.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final direct = _submit(200);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(s.values, [100]);
        release.complete();
        await Future.wait<Object?>([flushing, direct]);
      });
      expect(s.values, [100, 200]);
      expect(await store.list(), isEmpty);
    });
  });

  test('đăng xuất, đổi tài khoản không làm mất hay gửi nhầm mục chờ', () async {
    final s = _Server();
    await queue(s, 100);
    await ApiClient.logout();
    await OfflineCache.clear();
    expect(Outbox.items.value, isEmpty);

    await _login('u2');
    s.posts.clear();
    expect(Outbox.items.value, isEmpty);
    expect(await s.use(Outbox.flush), FlushResult.idle);
    expect(s.posts, isEmpty);

    await ApiClient.logout();
    await _login('u1');
    expect(Outbox.items.value, hasLength(1));
    expect(await s.use(Outbox.flush), FlushResult.done);
    expect(s.posts.single.headers['Authorization'], 'Bearer token-u1');
  });

  test('đăng nhập lại cùng tài khoản sau khi hết phiên thì thấy lại mục chờ và gửi được', () async {
    final s = _Server();
    await queue(s, 100);
    s.expired = true;
    await s.use(Outbox.flush);
    expect(ApiClient.sessionExpired.value, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await _login('u1');
    expect(ApiClient.sessionExpired.value, isFalse);
    expect(Outbox.items.value, hasLength(1));
    s
      ..expired = false
      ..posts.clear();
    expect(await s.use(Outbox.flush), FlushResult.done);
    expect(s.values, [100]);
  });

  group('SQLite trên máy', () {
    late Directory dir;

    setUpAll(sqfliteFfiInit);
    setUp(() async => dir = await Directory.systemTemp.createTemp('outbox_test'));
    tearDown(() async {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    Future<SqliteOutboxStore> open() => SqliteOutboxStore.open(factory: databaseFactoryFfi, path: '${dir.path}/o.db');

    OutboxItem item(String id) => OutboxItem(
          id: id, userId: 'u1', tenantId: 'tenant-1', kind: 'ticket', dedupeKey: id, title: 'Báo sự cố: Điện',
          payload: {'roomId': 1}, createdAt: DateTime(2026, 12, 26),
        );

    test('đóng mở lại còn đủ mục và ảnh, xóa thì xóa cả file, dọn thư mục thừa', () async {
      var sql = await open();
      final photo = OutboxFile(name: 'ảnh 1/..\\x.jpg', bytes: Uint8List.fromList([1, 2, 3]));
      await sql.add(item('b'), [photo, photo]);
      await sql.add(item('a'), const []);
      await sql.update(item('b').withState(failed: true, attempts: 2, error: 'Lỗi'));
      await sql.close();

      final orphan = Directory('${dir.path}/offline_outbox_files/orphan');
      await orphan.create(recursive: true);
      sql = await open();
      expect(await orphan.exists(), isFalse);
      final list = await sql.list();
      expect(list.map((i) => i.id), ['b', 'a']);
      expect((list.first.failed, list.first.attempts, list.first.error), (true, 2, 'Lỗi'));
      expect(list.first.payload, {'roomId': 1});
      final files = await sql.files('b');
      expect(files.map((f) => f.name), [photo.name, photo.name]);
      expect(files.last.bytes, [1, 2, 3]);

      await sql.delete('b');
      expect(await Directory('${dir.path}/offline_outbox_files/b').exists(), isFalse);
      expect((await sql.list()).single.id, 'a');
      await sql.close();
    });
  });

  group('giao diện', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void bigView(WidgetTester tester) {
      tester.view.physicalSize = const Size(1200, 3600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
    }

    Future<void> enqueue() => Outbox.enqueue(
          kind: 'meter',
          dedupeKey: OfflineWrites.meterKey(1, 2, '2026-12-01'),
          title: 'Điện phòng 101',
          payload: {'roomId': 1, 'serviceId': 2, 'billingMonth': '2026-12-01', 'newReading': 100.0},
        );

    testWidgets('gửi chỉ số khi mất mạng: báo đã lưu và đóng màn hình', (tester) async {
      bigView(tester);
      final s = _Server()..online = false;
      await s.use(() async {
        await tester.pumpWidget(MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MeterSubmitScreen(
                      roomId: 1,
                      roomLabel: '101',
                      serviceId: 2,
                      serviceName: 'Điện',
                      monthKey: '2026-12',
                      existing: MeterReading(
                        id: 1, roomId: 1, serviceId: 2, serviceName: 'Điện', billingMonth: '2026-12-01',
                        oldReading: 50, status: 'REJECTED', imageUrl: 'data:image/png;base64,$_png',
                      ),
                    ),
                  ),
                ),
                child: const Text('Mở'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('Mở'));
        await settle(tester);
        await tester.enterText(find.byType(TextField), '100');
        await tester.pump();
        await tester.tap(find.text('Gửi chỉ số'));
        await settle(tester);
      });
      expect(find.text('Chưa có mạng. Đã lưu trên máy, sẽ tự gửi khi có mạng.'), findsOneWidget);
      expect(find.byType(MeterSubmitScreen), findsNothing);
      expect(Outbox.items.value, hasLength(1));
    });

    testWidgets('báo sự cố khi mất mạng rồi gửi được: danh sách chờ hiện rồi biến mất', (tester) async {
      bigView(tester);
      final s = _Server();
      await s.use(() async {
        await tester.pumpWidget(const MaterialApp(home: TenantMaintenanceScreen()));
        await settle(tester);
        s.online = false;
        await tester.tap(find.text('Tạo Báo Cáo'));
        await settle(tester);
        await tester.enterText(find.byType(TextField), 'Hỏng đèn');
        await tester.tap(find.text('Gửi Báo Cáo'));
        await settle(tester);
        expect(find.text('Chưa có mạng. Đã lưu trên máy, sẽ tự gửi khi có mạng.'), findsOneWidget);
        expect(find.text('Đã gửi báo cáo sự cố tới Quản lý'), findsNothing);
        expect(find.text('Gửi Báo Cáo'), findsNothing);
        expect(find.text('Chờ gửi, sẽ tự gửi khi có mạng'), findsOneWidget);

        s
          ..online = true
          ..gets.clear();
        await Outbox.flush();
        await settle(tester);
        expect(find.text('Chờ gửi, sẽ tự gửi khi có mạng'), findsNothing);
        expect(s.gets, contains('/api/maintenance/my-tickets'));
      });
    });

    testWidgets('dải nhắc hiện rồi ẩn, xóa mục phải xác nhận', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: OutboxStrip())));
      expect(find.textContaining('mục chờ gửi'), findsNothing);
      await enqueue();
      await tester.pump();
      await tester.tap(find.text('1 mục chờ gửi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa'));
      await tester.pumpAndSettle();
      expect(find.text('Nội dung này chưa được gửi lên hệ thống và sẽ mất.'), findsOneWidget);
      await tester.tap(find.text('Xóa').last);
      await tester.pumpAndSettle();
      expect(find.text('Không còn mục nào chờ gửi.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('mục chờ gửi'), findsNothing);
    });

    Future<void> openExpired(WidgetTester tester, _Server s) async {
      await tester.pumpWidget(const MaterialApp(home: MainNavigationScreen(initialRole: UserRole.tenant)));
      await settle(tester);
    }

    testWidgets('hết phiên: nhắc đăng nhập lại, giữ mục chờ và bản lưu', (tester) async {
      bigView(tester);
      final s = _Server()..expired = true;
      await s.use(() async {
        await OfflineCache.write('u1|tenant-1|/api/motels?', {'name': 'Khu A'});
        await enqueue();
        await openExpired(tester, s);
        expect(find.text('Phiên đăng nhập đã hết hạn. Đăng nhập lại để gửi 1 mục đang chờ.'), findsOneWidget);
        expect(find.byType(OutboxStrip), findsNothing);
        expect(await store.list(), hasLength(1));
        final strip = find.byType(SessionExpiredStrip);
        expect(tester.getSize(strip).height, greaterThanOrEqualTo(48));

        await tester.tap(strip);
        await settle(tester);
      });
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(MainNavigationScreen), findsNothing);
      expect(await OfflineCache.read('u1|tenant-1|/api/motels?'), isNotNull);
      expect(await store.list(), hasLength(1));
    });

    testWidgets('hết phiên mà không còn mục chờ: chỉ nhắc đăng nhập lại', (tester) async {
      bigView(tester);
      final s = _Server()..expired = true;
      await s.use(() => openExpired(tester, s));
      expect(find.text('Phiên đăng nhập đã hết hạn. Chạm để đăng nhập lại.'), findsOneWidget);
    });

    testWidgets('bộ hẹn giờ: giãn dần, gửi khi quay lại app, không còn hẹn giờ sau khi hủy', (tester) async {
      final s = _Server()..online = false;
      final runner = OutboxRunner();
      await s.use(() async {
        await enqueue();
        runner.start();
        await tester.pump(const Duration(milliseconds: 100));
        expect(s.posts, hasLength(1));
        await tester.pump(const Duration(seconds: 10));
        expect(s.posts, hasLength(2));
        await tester.pump(const Duration(seconds: 10));
        expect(s.posts, hasLength(2));
        await tester.pump(const Duration(seconds: 10));
        expect(s.posts, hasLength(3));

        s.online = true;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump(const Duration(milliseconds: 100));
        expect(s.posts, hasLength(4));
        expect(Outbox.items.value, isEmpty);

        // Mục mới được gửi sau khoảng 3 giây.
        await enqueue();
        await tester.pump(const Duration(seconds: 2));
        expect(s.posts, hasLength(4));
        await tester.pump(const Duration(seconds: 2));
        expect(s.posts, hasLength(5));

        s.online = false;
        await enqueue();
        await tester.pump(const Duration(seconds: 4));
        runner.dispose();
      });
      // testWidgets tự báo lỗi nếu còn hẹn giờ treo.
    });

    testWidgets('mất mạng thì cảnh báo trước khi đăng xuất, kể cả khi không còn mục chờ', (tester) async {
      bigView(tester);
      final s = _Server();
      await s.use(() async {
        await tester.pumpWidget(const MaterialApp(home: MainNavigationScreen(initialRole: UserRole.tenant)));
        await settle(tester);
        s.online = false;
        OfflineStatus.showingCache(DateTime.now());
        tester.widget<MobileHeader>(find.byType(MobileHeader)).onOpenMenu();
        await settle(tester);
        final logout = tester.widget<MobileMenuDrawer>(find.byType(MobileMenuDrawer)).onLogout!;
        logout();
        await settle(tester);
        expect(find.text('Đang không có mạng'), findsOneWidget);
        expect(find.textContaining('phải có mạng mới đăng nhập lại được'), findsOneWidget);
        await tester.tap(find.text('Ở lại'));
        await settle(tester);
        expect(ApiClient.accessToken, isNotNull);

        logout();
        await settle(tester);
        await tester.tap(find.text('Vẫn đăng xuất'));
        await settle(tester);
        expect(ApiClient.accessToken, isNull);
      });
    });

    testWidgets('mở app gửi được mục chờ thì báo số mục; đăng xuất thì hỏi trước', (tester) async {
      bigView(tester);
      final s = _Server();
      await s.use(() async {
        await enqueue();
        await tester.pumpWidget(const MaterialApp(home: MainNavigationScreen(initialRole: UserRole.tenant)));
        await settle(tester);
        expect(find.text('Đã gửi 1 mục đã lưu trên máy.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);

        s.online = false;
        await enqueue();
        await settle(tester);
        expect(find.text('1 mục chờ gửi'), findsOneWidget);
        tester.widget<MobileHeader>(find.byType(MobileHeader)).onOpenMenu();
        await settle(tester);
        final logout = tester.widget<MobileMenuDrawer>(find.byType(MobileMenuDrawer)).onLogout!;
        // Còn mục chờ thì hỏi trước: "Ở lại" giữ nguyên phiên.
        logout();
        await settle(tester);
        expect(find.text('Còn 1 mục chưa gửi'), findsOneWidget);
        await tester.tap(find.text('Ở lại'));
        await settle(tester);
        expect(ApiClient.accessToken, isNotNull);
        expect(find.byType(MainNavigationScreen), findsOneWidget);

        logout();
        await settle(tester);
        await tester.tap(find.text('Vẫn đăng xuất'));
        await settle(tester);
        expect(ApiClient.accessToken, isNull);
      });
      expect(find.text('Còn 1 mục chưa gửi, sẽ gửi khi bạn đăng nhập lại.'), findsOneWidget);
      expect(await store.list(), hasLength(1));
    });
  });
}
