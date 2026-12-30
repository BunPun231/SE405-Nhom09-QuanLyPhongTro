import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/core/offline/offline_sync.dart';
import 'package:room_rental_mobile/presentation/widgets/online_only.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Máy chủ có ETag: trả 304 khi client gửi đúng mã.
class _Server {
  bool online = true;
  String etag = 'W/"v1"';
  final requests = <http.Request>[];

  late final client = MockClient((req) async {
    requests.add(req);
    if (!online) throw const SocketException('Network is unreachable');
    if (req.headers['If-None-Match'] == etag) return http.Response('', 304);
    return http.Response(jsonEncode({'data': {'name': etag, 'idCardNumber': '012345678901'}}), 200,
        headers: {'etag': etag, 'content-type': 'application/json'});
  });

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(f, () => client);
}

void main() {
  late MemoryOfflineStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = MemoryOfflineStore();
    await OfflineCache.useStore(store);
    await ApiClient.logout();
    await ApiClient.setSession(accessToken: 'token-u1', tenantId: 'tenant-1', userId: 'u1');
    OfflineStatus.backOnline();
  });

  tearDown(() => OfflineCache.useStore(null));

  test('tải sẵn gửi If-None-Match, 304 thì giữ dữ liệu và làm mới giờ lưu; màn hình thì không gửi', () async {
    final s = _Server();
    Future<dynamic> load() => ApiClient.get('/api/motels/1');
    Future<dynamic> quiet() => OfflineQuiet().run(load);
    const key = 'u1|tenant-1|/api/motels/1?';

    await s.use(quiet);
    final first = (await store.read(key))!;
    expect(first.etag, s.etag);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final copy = await s.use(quiet) as Map;
    expect(s.requests.last.headers['If-None-Match'], s.etag);
    expect(copy['name'], s.etag);
    expect((await store.read(key))!.savedAt.isAfter(first.savedAt), isTrue);

    final full = await s.use(load) as Map;
    expect(s.requests.last.headers.containsKey('If-None-Match'), isFalse);
    expect(full['idCardNumber'], '012345678901');

    s.etag = 'W/"v2"';
    expect((await s.use(quiet) as Map)['name'], 'W/"v2"');
    expect((await store.read(key))!.etag, 'W/"v2"');
  });

  testWidgets('đang offline: dò mạng mỗi 10 giây, có mạng thì tắt banner; hủy thì hết hẹn giờ', (tester) async {
    await OfflineCache.useStore(null); // không tải sẵn, để chỉ còn request dò mạng
    final s = _Server()..online = false;
    final sync = OfflineSync(UserRole.admin);
    await s.use(() async {
      sync.start();
      OfflineStatus.showingCache(DateTime.now());
      await tester.pump(const Duration(seconds: 11));
      expect(s.requests.single.url.path, OfflineSync.probePath);
      expect(OfflineStatus.savedAt.value, isNotNull);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 2));
      expect(s.requests, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      s.online = true;
      // Request dò phải bắt đầu sau lần trả bản lưu.
      await tester.pump(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 50));
      expect(OfflineStatus.savedAt.value, isNull);
      await tester.pump(const Duration(minutes: 2));
      expect(s.requests, hasLength(2));
      sync.dispose();
    });
  });

  testWidgets('OnlineOnly: offline thì mờ, chặn bấm và báo lý do', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(child: OnlineOnly(child: ElevatedButton(onPressed: () => taps++, child: const Text('Xóa')))),
      ),
    ));
    await tester.tap(find.text('Xóa'));
    expect(taps, 1);

    OfflineStatus.showingCache(DateTime.now());
    await tester.pump();
    await tester.tap(find.text('Xóa'), warnIfMissed: false);
    await tester.pump();
    expect(taps, 1);
    expect(find.text('Chức năng này cần có mạng'), findsOneWidget);
    expect(tester.widget<Opacity>(find.ancestor(of: find.text('Xóa'), matching: find.byType(Opacity)).first).opacity,
        lessThan(1));

    OfflineStatus.backOnline();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa'));
    expect(taps, 2);
  });
}
