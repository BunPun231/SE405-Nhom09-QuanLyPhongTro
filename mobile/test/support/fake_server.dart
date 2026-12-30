import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Máy chủ giả: ghi lại request và trả lời theo đường dẫn đã khai báo.
class FakeServer {
  final requests = <http.Request>[];
  final _routes = <String, FutureOr<http.Response> Function(http.Request)>{};

  /// Trả `{"data": ...}` với mã [status] cho `METHOD /path`.
  void on(String method, String path, Object? data, {int status = 200}) {
    _routes['$method $path'] = (_) => jsonResponse({'data': data}, status);
  }

  /// Trả lỗi theo khuôn của backend.
  void fail(String method, String path, int status, {String? code, String? message}) {
    _routes['$method $path'] = (_) => jsonResponse(
        {'success': false, if (code != null) 'code': code, if (message != null) 'message': message}, status);
  }

  void handle(String method, String path, FutureOr<http.Response> Function(http.Request) reply) {
    _routes['$method $path'] = reply;
  }

  static http.Response jsonResponse(Object? body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status,
          headers: {'content-type': 'application/json; charset=utf-8'});

  Future<T> run<T>(Future<T> Function() body) => http.runWithClient(
        body,
        () => MockClient((req) async {
          requests.add(req);
          final route = _routes['${req.method} ${req.url.path}'];
          if (route == null) return jsonResponse({'code': 'NOT_FOUND'}, 404);
          return route(req);
        }),
      );

  http.Request get last => requests.last;
  Map<String, dynamic> get lastBody => jsonDecode(last.body) as Map<String, dynamic>;
  Map<String, String> get lastQuery => last.url.queryParameters;
}

/// Đăng nhập giả trước mỗi test, bản lưu offline nằm trong bộ nhớ.
void useSignedInSession({String userId = 'user-1', String tenantId = 'tenant-1'}) {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await ApiClient.logout();
    await OfflineCache.useStore(MemoryOfflineStore());
    await ApiClient.setSession(accessToken: 'token', tenantId: tenantId, userId: userId);
  });
  tearDown(() => OfflineCache.useStore(null));
}

/// Kiểm tra lỗi API theo mã trạng thái.
Matcher apiError(int status) =>
    throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', status));
