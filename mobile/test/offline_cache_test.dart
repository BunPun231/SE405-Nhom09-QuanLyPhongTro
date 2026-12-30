import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/presentation/widgets/offline_banner.dart';
import 'package:room_rental_mobile/presentation/widgets/online_only.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

/// Máy chủ giả: trả [body] khi [online], còn không thì như mất mạng.
class _Server {
  bool online = true;
  int calls = 0;
  Object body = {'data': {'id': 1, 'name': 'Khu A'}};
  int status = 200;

  MockClient get client => MockClient((req) async {
        calls++;
        if (!online) throw const SocketException('Network is unreachable');
        return _json(body, status);
      });
}

Future<T> _with<T>(_Server s, Future<T> Function() f) => http.runWithClient(f, () => s.client);

Future<void> _login(String userId) async {
  await ApiClient.setSession(accessToken: 'token-$userId', tenantId: 'tenant-1', userId: userId);
}

void main() {
  late MemoryOfflineStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = MemoryOfflineStore();
    await OfflineCache.useStore(store);
    OfflineStatus.backOnline();
    await _login('u1');
  });

  tearDown(() => OfflineCache.useStore(null));

  group('xem offline qua ApiClient.get', () {
    test('có mạng: trả dữ liệu máy chủ và lưu lại', () async {
      final s = _Server();
      final data = await _with(s, () => ApiClient.get('/api/motels/1'));
      expect(data, {'id': 1, 'name': 'Khu A'});
      expect((await store.index()).keys.single, contains('/api/motels/1'));
      expect(OfflineStatus.savedAt.value, isNull);
    });

    test('mất mạng: trả bản lưu và bật banner, có mạng lại thì tắt', () async {
      final s = _Server();
      await _with(s, () => ApiClient.get('/api/motels/1'));
      s.online = false;
      final data = await _with(s, () => ApiClient.get('/api/motels/1'));
      expect(data, {'id': 1, 'name': 'Khu A'});
      expect(OfflineStatus.savedAt.value, isNotNull);
      expect(OfflineStatus.disconnected.value, isTrue);

      s.online = true;
      await _with(s, () => ApiClient.get('/api/motels/1'));
      expect(OfflineStatus.savedAt.value, isNull);
    });

    test('mất mạng và chưa có bản lưu: báo chưa có dữ liệu offline', () async {
      final s = _Server()..online = false;
      await expectLater(
        _with(s, () => ApiClient.get('/api/contracts/active')),
        throwsA(isA<ApiException>()
            .having((e) => e.message, 'message', ApiMessages.noOfflineData)
            .having((e) => e.isNetworkError, 'isNetworkError', true)),
      );
    });

    test('máy chủ từ chối (4xx) thì báo lỗi, không dùng bản lưu', () async {
      final s = _Server();
      await _with(s, () => ApiClient.get('/api/motels/1'));
      s
        ..status = 403
        ..body = {'message': 'Bạn không có quyền xem khu trọ này', 'code': 'FORBIDDEN'};
      await expectLater(
        _with(s, () => ApiClient.get('/api/motels/1')),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403)),
      );
      expect(OfflineStatus.savedAt.value, isNull);
    });

    test('mạng yếu: có bản lưu thì chỉ chờ một lúc rồi hiện bản lưu', () async {
      final s = _Server();
      await _with(s, () => ApiClient.get('/api/motels/1'));
      ApiClient.offlineFallbackTimeout = const Duration(milliseconds: 50);
      addTearDown(() => ApiClient.offlineFallbackTimeout = const Duration(seconds: 5));
      final slow = MockClient((req) => Future.delayed(const Duration(milliseconds: 300), () => _json({'data': {'id': 1, 'name': 'Khu A (mới)'}})));

      final sw = Stopwatch()..start();
      final data = await http.runWithClient(() => ApiClient.get('/api/motels/1'), () => slow);
      expect(sw.elapsedMilliseconds, lessThan(300));
      expect(data, {'id': 1, 'name': 'Khu A'});
      expect(OfflineStatus.savedAt.value, isNotNull);
      expect(OfflineStatus.disconnected.value, isFalse, reason: 'mạng chậm thì không khóa nút');

      // Request chậm vẫn chạy tiếp và cập nhật bản lưu cho lần sau.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final key = (await store.index()).keys.single;
      expect((await OfflineCache.read(key))!.data, {'id': 1, 'name': 'Khu A (mới)'});
    });

    test('mạng yếu rồi hỏng hẳn: lúc đó mới coi là mất mạng', () async {
      await _with(_Server(), () => ApiClient.get('/api/motels/1'));
      ApiClient.offlineFallbackTimeout = const Duration(milliseconds: 50);
      addTearDown(() => ApiClient.offlineFallbackTimeout = const Duration(seconds: 5));
      final dying = MockClient((_) => Future.delayed(
          const Duration(milliseconds: 200), () => throw const SocketException('Connection reset')));
      await http.runWithClient(() => ApiClient.get('/api/motels/1'), () => dying);
      expect(OfflineStatus.disconnected.value, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(OfflineStatus.disconnected.value, isTrue);
    });

    test('đang mất mạng mà gửi được dữ liệu thì mở lại nút', () async {
      OfflineStatus.showingCache(DateTime.now());
      expect(OfflineStatus.disconnected.value, isTrue);
      await _with(_Server(), () => ApiClient.post('/api/x'));
      expect(OfflineStatus.disconnected.value, isFalse);
    });

    test('request chậm hỏng muộn không khóa nút nếu máy chủ vừa trả lời request khác', () async {
      final started = OfflineStatus.replies;
      OfflineStatus.showingCache(DateTime.now(), slow: true);
      OfflineStatus.reached();
      OfflineStatus.lost(repliesAtStart: started);
      expect(OfflineStatus.disconnected.value, isFalse);
    });

    test('không lưu thông tin chuyển khoản, khuôn mặt, hoặc khi gọi fresh', () async {
      final s = _Server();
      await _with(s, () => ApiClient.get('/api/v1/invoices/5/payment-info'));
      await _with(s, () => ApiClient.get('/api/faces'));
      await _with(s, () => ApiClient.get('/api/v1/invoices/5', offlineCache: false));
      expect(await store.index(), isEmpty);
    });

    test('bản lưu tách theo tài khoản', () async {
      final s = _Server();
      await _with(s, () => ApiClient.get('/api/motels/1'));
      await _login('u2');
      s.online = false;
      await expectLater(_with(s, () => ApiClient.get('/api/motels/1')), throwsA(isA<ApiException>()));
    });

    test('tham số khác thứ tự vẫn ra cùng bản lưu', () {
      final a = OfflineCache.keyFor(Uri.parse('http://x/api/v1/invoices?page=0&size=20'), userId: 'u', tenantId: 't');
      final b = OfflineCache.keyFor(Uri.parse('http://x/api/v1/invoices?size=20&page=0'), userId: 'u', tenantId: 't');
      expect(a, b);
      expect(OfflineCache.keyFor(Uri.parse('http://x/api/motels'), userId: null, tenantId: 't'), isNull);
    });

    test('đăng xuất thì xóa hết bản lưu', () async {
      await _with(_Server(), () => ApiClient.get('/api/motels/1'));
      await ApiClient.logout();
      expect(await store.index(), isEmpty);
    });
  });

  group('lọc dữ liệu trước khi lưu', () {
    test('bỏ số CCCD, ảnh CCCD và ảnh nhúng, giữ phần còn lại', () async {
      final s = _Server()
        ..body = {
          'data': {
            'fullName': 'Nguyễn Văn A',
            'phone': '0901234567',
            'idCardNumber': '079090000000',
            'idCardFrontUrl': 'data:image/jpeg;base64,AAAA',
            'idCardBackUrl': 'https://cdn.example.com/back.jpg',
            'avatarUrl': 'data:image/png;base64,BBBB',
            'readings': [
              {'imageUrl': 'A' * 5000, 'newReading': 120},
            ],
          },
        };
      await _with(s, () => ApiClient.get('/api/residents/r1'));
      final key = (await store.index()).keys.single;
      final saved = jsonDecode((await store.read(key))!.body) as Map<String, dynamic>;
      expect(saved['fullName'], 'Nguyễn Văn A');
      expect(saved['phone'], '0901234567');
      expect(saved['idCardNumber'], isNull);
      expect(saved['idCardFrontUrl'], isNull);
      expect(saved['idCardBackUrl'], isNull);
      expect(saved['avatarUrl'], isNull);
      expect(saved['readings'][0], {'imageUrl': null, 'newReading': 120});
    });
  });

  group('SQLite trên máy', () {
    late Directory dir;
    late SqliteOfflineStore sql;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('offline_cache_test');
      sql = await SqliteOfflineStore.open(factory: databaseFactoryFfi, path: '${dir.path}/cache.db');
    });

    tearDown(() async {
      await sql.clear();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    test('ghi, đọc lại, ghi đè', () async {
      final t = DateTime.fromMillisecondsSinceEpoch(1000);
      await sql.write('k', '{"a":1}', t);
      await sql.write('k', '{"a":2}', t.add(const Duration(seconds: 1)));
      final e = await sql.read('k');
      expect(e!.body, '{"a":2}');
      expect((await sql.index()).keys, ['k']);
    });

    test('nội dung lớn ghi ra file riêng, xóa file khi ghi đè hoặc xóa', () async {
      final big = jsonEncode({'x': 'a' * (SqliteOfflineStore.inlineLimit + 10)});
      await sql.write('big', big, DateTime.now());
      expect((await sql.read('big'))!.body, big);
      final filesDir = Directory('${dir.path}/offline_cache_files');
      expect(filesDir.listSync(), hasLength(1));

      await sql.write('big', '{"small":true}', DateTime.now());
      expect(filesDir.listSync(), isEmpty);
      expect((await sql.read('big'))!.body, '{"small":true}');
    });

    test('chỉ giữ số bản mới nhất', () async {
      for (var i = 0; i < 5; i++) {
        await sql.write('k$i', '{}', DateTime.fromMillisecondsSinceEpoch(1000 + i));
      }
      await sql.prune(2);
      expect((await sql.index()).keys.toSet(), {'k3', 'k4'});
    });
  });

  testWidgets('banner offline hiện thời điểm lưu và không làm mất màn hình đang mở', (tester) async {
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => OfflineBanner(child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Chi tiết')))),
            child: const Text('Mở'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();

    OfflineStatus.showingCache(DateTime(2026, 12, 26, 9, 5));
    await tester.pump();
    expect(find.text('Đang offline, cập nhật lúc 09:05 26/12'), findsOneWidget);
    expect(find.text('Chi tiết'), findsOneWidget);

    OfflineStatus.backOnline();
    await tester.pump();
    expect(find.textContaining('Đang offline'), findsNothing);
    expect(find.text('Chi tiết'), findsOneWidget);
  });

  testWidgets('nút cần mạng: mạng chậm vẫn bấm được, mất mạng thì khóa', (tester) async {
    addTearDown(OfflineStatus.backOnline);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => OfflineBanner(child: child!),
      home: Scaffold(
        body: OnlineOnly(child: ElevatedButton(onPressed: () => taps++, child: const Text('Lưu'))),
      ),
    ));
    OfflineStatus.showingCache(DateTime(2026, 12, 26, 9, 5), slow: true);
    await tester.pump();
    expect(find.text('Mạng chậm, đang xem bản lưu lúc 09:05 26/12'), findsOneWidget);
    await tester.tap(find.text('Lưu'));
    expect(taps, 1);

    OfflineStatus.showingCache(DateTime(2026, 12, 26, 9, 5));
    await tester.pump();
    expect(find.textContaining('Đang offline'), findsOneWidget);
    await tester.tap(find.text('Lưu'), warnIfMissed: false);
    await tester.pump();
    expect(taps, 1);
    expect(find.text(OnlineOnly.message), findsOneWidget);
  });
}
