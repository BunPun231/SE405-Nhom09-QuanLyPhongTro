import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/face_store.dart';
import 'package:room_rental_mobile/core/offline/gate_scans.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_writes.dart';
import 'package:room_rental_mobile/core/offline/outbox.dart';
import 'package:room_rental_mobile/core/offline/outbox_store.dart';
import 'package:room_rental_mobile/core/services/face_recognition_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/gate_kiosk.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> _face(String id) => {
      'userId': id,
      'name': 'Người $id',
      'embeddings': [List<double>.filled(512, 0.5)],
    };

class _Server {
  bool online = true;
  int status = 200;
  List<String> faces = ['a', 'b'];
  String role = 'MANAGER';
  final posts = <http.Request>[];

  late final client = MockClient((req) async {
    if (req.method == 'POST') posts.add(req);
    if (!online) throw const SocketException('Network is unreachable');
    if (status != 200) return _json({'code': 'UNAUTHORIZED'}, status);
    if (req.url.path == '/api/public/auth/login') {
      return _json({'data': {'accessToken': 't', 'userId': 'u9', 'tenantId': 'tenant-1', 'role': role, 'fullName': 'Q'}});
    }
    if (req.url.path == '/api/faces') return _json({'data': faces.map(_face).toList()});
    return _json({'data': <String, Object>{}});
  });

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(f, () => client);
}

Future<void> _login([String userId = 'u1', String tenantId = 'tenant-1']) =>
    ApiClient.setSession(accessToken: 'token-$userId', tenantId: tenantId, userId: userId);

Future<Set<String>> _refresh(_Server s) async =>
    (await s.use(() => FaceRecognitionService.getRegisteredFaces(forceRefresh: true))).keys.toSet();

void main() {
  late MemoryOutboxStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineCache.useStore(null);
    await ApiClient.logout();
    store = MemoryOutboxStore();
    await Outbox.useStore(store);
    await _login();
    OfflineStatus.backOnline();
    OfflineWrites.registerSenders();
  });

  tearDown(() => Outbox.useStore(null));

  group('khuôn mặt', () {
    test('tải thất bại (mất mạng, 401) thì giữ mẫu; chỉ lần tải được mới bỏ mẫu cũ', () async {
      final s = _Server();
      expect(await _refresh(s), {'face_a', 'face_b'});
      s.online = false;
      expect(await _refresh(s), {'face_a', 'face_b'});
      s
        ..online = true
        ..status = 500;
      expect(await _refresh(s), {'face_a', 'face_b'});
      s.status = 401;
      expect(await _refresh(s), {'face_a', 'face_b'});
      expect(ApiClient.accessToken, isNull);
      // Hết phiên: máy quét vẫn nhận ra người đã lưu.
      expect(await _refresh(s), {'face_a', 'face_b'});

      await _login();
      s
        ..status = 200
        ..faces = ['b'];
      expect(await _refresh(s), {'face_b'});
      expect(await FaceStore.keys(), {'face_b'});
    });

    test('đăng xuất hoặc đổi tài khoản thì xóa mẫu', () async {
      final s = _Server();
      await _refresh(s);
      await ApiClient.logout();
      expect(await FaceStore.keys(), isEmpty);
      await _login();
      await _refresh(s);
      await _login('u2', 'tenant-2');
      expect(await FaceStore.keys(), isEmpty);
      s.online = false;
      expect(await _refresh(s), isEmpty);
    });
  });

  group('lượt quét', () {
    Future<void> scan(String id) => GateScans.record(userId: id, userName: 'Người $id', similarity: 0.8);

    test('mỗi người một lần trong 30 giây, gửi đúng hợp đồng, không báo "Đã gửi"', () async {
      final flushed = <int>[];
      final sub = Outbox.flushed.listen(flushed.add);
      addTearDown(sub.cancel);
      await scan('a');
      await scan('a');
      await scan('b');
      expect(await store.list(), hasLength(2));

      final s = _Server();
      await s.use(Outbox.flush);
      final body = jsonDecode(utf8.decode(s.posts.first.bodyBytes)) as Map;
      expect(s.posts.first.url.path, '/api/gate/access-logs');
      expect(body.keys.toSet(), {'clientRequestId', 'userId', 'userName', 'similarity', 'scannedAt'});
      expect(DateTime.parse(body['scannedAt'] as String).isUtc, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(flushed, isEmpty);
    });

    test('hết phiên vẫn xếp hàng cho đúng tài khoản, đăng nhập lại thì gửi', () async {
      await GateScans.rememberOwner();
      final s = _Server()..status = 401;
      await s.use(() async {
        try {
          await ApiClient.get('/api/faces');
        } on ApiException catch (_) {}
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ApiClient.userId, isNull);

      await scan('c');
      final item = (await store.list()).single;
      expect((item.userId, item.tenantId), ('u1', 'tenant-1'));
      await _login();
      expect(Outbox.items.value, hasLength(1));
    });
  });

  group('máy quét', () {
    Widget kiosk() => MaterialApp(home: GateKiosk(scanner: (_) => const Text('ĐANG QUÉT')));

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('chưa đăng nhập: chỉ nhận tài khoản quản lý', (tester) async {
      await ApiClient.logout();
      final s = _Server()..role = 'RESIDENT';
      await s.use(() async {
        await tester.pumpWidget(kiosk());
        await settle(tester);
        await tester.enterText(find.byType(TextField).first, '0900000000');
        await tester.enterText(find.byType(TextField).last, 'matkhau123');
        await tester.tap(find.text('Đăng nhập'));
        await settle(tester);
        expect(find.text('Chỉ tài khoản quản lý mới dùng được máy quét cổng.'), findsOneWidget);
        expect(ApiClient.accessToken, isNull);

        s.role = 'MANAGER';
        await tester.tap(find.text('Đăng nhập'));
        await settle(tester);
        expect(find.text('ĐANG QUÉT'), findsOneWidget);
      });
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('phiên đã hết từ trước: vẫn vào màn quét', (tester) async {
      await GateScans.rememberOwner();
      final prefs = await SharedPreferences.getInstance();
      final s = _Server()..status = 401;
      await s.use(() async {
        try {
          await ApiClient.get('/api/faces');
        } on ApiException catch (_) {}
      });
      await tester.pump(const Duration(milliseconds: 50));
      expect(prefs.getString('access_token'), isNull);
      ApiClient.sessionExpired.value = false;
      await tester.pumpWidget(kiosk());
      await settle(tester);
      expect(find.text('ĐANG QUÉT'), findsOneWidget);
      expect(ApiClient.sessionExpired.value, isTrue);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
