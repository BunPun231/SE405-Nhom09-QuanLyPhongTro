import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Máy chủ chỉ nhận [valid]; gia hạn thì cấp token mới.
class _Server {
  String valid = 'access-2';
  bool online = true;
  int renewStatus = 200;
  bool loseRenewals = false;
  Completer<void>? holdRenew;
  final requests = <http.Request>[];

  List<http.Request> at(String path) => requests.where((r) => r.url.path == path).toList();
  List<http.Request> get renewals => at('/api/public/auth/refresh');

  http.Response _json(Object body, int status) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

  late final client = MockClient((req) async {
    requests.add(req);
    if (!online) throw const SocketException('Network is unreachable');
    if (req.url.path == '/api/public/auth/refresh') {
      await holdRenew?.future;
      if (loseRenewals) throw const SocketException('lost');
      if (renewStatus != 200) return _json({'code': 'X', 'message': 'Lỗi'}, renewStatus);
      return _json({
        'data': {'accessToken': valid, 'refreshToken': 'refresh-2'},
      }, 200);
    }
    if (req.url.path == '/api/public/auth/logout') return _json({'data': null}, 200);
    if (req.headers['Authorization'] != 'Bearer $valid') return _json({'code': 'MSG04', 'message': 'Hết hạn'}, 401);
    return _json({'data': 'ok'}, 200);
  });

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(f, () => client);
}

Future<void> _login({String? refresh = 'refresh-1', String user = 'u1'}) => ApiClient.setSession(
    accessToken: 'access-1', refreshToken: refresh, tenantId: 'tenant-1', userId: user);

void main() {
  late _Server s;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ApiClient.logout();
    await OfflineCache.useStore(MemoryOfflineStore());
    await _login();
    s = _Server();
  });

  tearDown(() => OfflineCache.useStore(null));

  test('hết hạn thì tự gia hạn rồi gửi lại, người dùng không thấy gì', () async {
    expect(await s.use(() => ApiClient.post('/api/x', body: {'a': 1})), 'ok');
    expect(s.at('/api/x').map((r) => r.headers['Authorization']), ['Bearer access-1', 'Bearer access-2']);
    expect(s.at('/api/x').last.body, '{"a":1}');
    expect(jsonDecode(s.renewals.single.body), {'refreshToken': 'refresh-1'});
    // Kèm token hết hạn thì máy chủ chặn luôn request gia hạn.
    expect(s.renewals.single.headers.containsKey('Authorization'), isFalse);
    expect(ApiClient.sessionExpired.value, isFalse);
    expect(ApiClient.userId, 'u1');
    expect(ApiClient.tenantId, 'tenant-1');
  });

  test('mọi kiểu request đều tự gia hạn, kể cả gửi ảnh', () async {
    final calls = <Future<dynamic> Function()>[
      () => ApiClient.get('/api/x'),
      () => ApiClient.put('/api/x'),
      () => ApiClient.patch('/api/x'),
      () => ApiClient.delete('/api/x'),
      () => ApiClient.getBytes('/api/x'),
      () => ApiClient.postMultipart('/api/x',
          files: [http.MultipartFile.fromBytes('file', utf8.encode('ANH-DONG-HO'), filename: 'a.jpg')]),
    ];
    for (final call in calls) {
      await _login();
      s.requests.clear();
      await s.use(call);
      expect(s.renewals, hasLength(1));
      expect(s.at('/api/x'), hasLength(2));
    }
    expect(s.at('/api/x').last.body, allOf(contains('ANH-DONG-HO'), contains('filename="a.jpg"')));
  });

  test('nhiều request cùng hết hạn chỉ gia hạn một lần', () async {
    await s.use(() => Future.wait([for (var i = 0; i < 5; i++) ApiClient.get('/api/x$i')]));
    expect(s.renewals, hasLength(1));
  });

  test('mở lại app vẫn gia hạn được, mã gia hạn trên máy đã mã hóa', () async {
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('refresh_token'), isNot(contains('refresh-1')));
    await ApiClient.init();
    expect(await s.use(() => ApiClient.get('/api/x')), 'ok');
    expect(jsonDecode(s.renewals.single.body), {'refreshToken': 'refresh-1'});
  });

  for (final status in [401, 403]) {
    test('máy chủ từ chối gia hạn ($status) thì phải đăng nhập lại', () async {
      s.renewStatus = status;
      await expectLater(
        s.use(() => ApiClient.get('/api/x')),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
      );
      expect(ApiClient.sessionExpired.value, isTrue);
      expect(ApiClient.accessToken, isNull);
      expect(s.at('/api/x'), hasLength(1));
    });
  }

  test('máy chủ lỗi hoặc mất mạng lúc gia hạn thì giữ phiên, lần sau gia hạn tiếp', () async {
    s.renewStatus = 500;
    await expectLater(s.use(() => ApiClient.post('/api/x')), throwsA(isA<ApiException>()));
    expect(ApiClient.accessToken, 'access-1');
    expect(ApiClient.sessionExpired.value, isFalse);

    s
      ..renewStatus = 200
      ..loseRenewals = true;
    await expectLater(s.use(() => ApiClient.post('/api/x')),
        throwsA(isA<ApiException>().having((e) => e.isNetworkError, 'isNetworkError', isTrue)));
    expect(ApiClient.accessToken, 'access-1');

    s.loseRenewals = false;
    expect(await s.use(() => ApiClient.post('/api/x')), 'ok');
  });

  test('chưa có mã gia hạn (bản app cũ) thì báo hết phiên như trước', () async {
    await _login(refresh: null);
    await expectLater(s.use(() => ApiClient.get('/api/x')), throwsA(isA<ApiException>()));
    expect(s.renewals, isEmpty);
    expect(ApiClient.sessionExpired.value, isTrue);
  });

  test('đổi tài khoản lúc đang gia hạn: không ghi đè phiên mới', () async {
    s.holdRenew = Completer<void>();
    final old = s.use(() => ApiClient.post('/api/x'));
    final failed = expectLater(old, throwsA(isA<ApiException>()));
    while (s.renewals.isEmpty) {
      await Future<void>.delayed(Duration.zero);
    }
    await s.use(ApiClient.logout);
    await ApiClient.setSession(accessToken: 'token-u2', refreshToken: 'refresh-u2', userId: 'u2');
    s.holdRenew!.complete();
    await failed;
    expect(ApiClient.accessToken, 'token-u2');
    expect(ApiClient.userId, 'u2');
    expect(ApiClient.sessionExpired.value, isFalse);
    expect(s.at('/api/x'), hasLength(1));
  });

  test('đăng xuất thì xóa mã gia hạn và báo máy chủ; mất mạng vẫn đăng xuất được', () async {
    await s.use(ApiClient.logout);
    expect(jsonDecode(s.at('/api/public/auth/logout').single.body), {'refreshToken': 'refresh-1'});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('refresh_token'), isNull);

    await _login();
    s.online = false;
    await s.use(ApiClient.logout);
    expect(ApiClient.accessToken, isNull);
  });
}
