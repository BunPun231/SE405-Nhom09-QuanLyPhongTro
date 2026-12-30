import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/network/error_messages.dart';
import 'package:room_rental_mobile/core/utils/error_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_server.dart';

String jwt(Map<String, dynamic> payload) =>
    'h.${base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '')}.s';

void main() {
  useSignedInSession(userId: 'user-7', tenantId: 'tenant-7');
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('Header và địa chỉ', () {
    test('request mang token, mã khu trọ và kiểu JSON', () async {
      server.on('GET', '/api/x', 1);
      await server.run(() => ApiClient.get('/api/x', offlineCache: false));
      expect(server.last.headers['Authorization'], 'Bearer token');
      expect(server.last.headers['X-Tenant-Id'], 'tenant-7');
      expect(server.last.headers['Accept'], 'application/json');
    });

    test('tham số truy vấn được chuyển thành chuỗi', () async {
      server.on('GET', '/api/x', 1);
      await server.run(() => ApiClient.get('/api/x', params: {'a': 1, 'b': true}, offlineCache: false));
      expect(server.lastQuery, {'a': '1', 'b': 'true'});
    });

    test('đăng xuất thì không còn gửi token và mã khu', () async {
      await ApiClient.logout();
      server.on('GET', '/api/x', 1);
      await server.run(() => ApiClient.get('/api/x', offlineCache: false));
      expect(server.last.headers.containsKey('Authorization'), isFalse);
      expect(server.last.headers.containsKey('X-Tenant-Id'), isFalse);
      expect(ApiClient.userId, isNull);
    });

    test('địa chỉ mặc định là cổng 8080 khi không cấu hình', () {
      expect(ApiClient.baseUrl, endsWith(':8080'));
    });
  });

  group('Đọc phản hồi', () {
    test('bóc trường data nếu có, không thì trả nguyên', () async {
      server.handle('GET', '/api/raw', (_) => FakeServer.jsonResponse({'a': 1}));
      server.on('GET', '/api/wrapped', {'b': 2});
      expect(await server.run(() => ApiClient.get('/api/raw', offlineCache: false)), {'a': 1});
      expect(await server.run(() => ApiClient.get('/api/wrapped', offlineCache: false)), {'b': 2});
    });

    test('thân rỗng trả null', () async {
      server.handle('DELETE', '/api/x', (_) => http.Response('', 204));
      expect(await server.run(() => ApiClient.delete('/api/x')), isNull);
    });

    test('PUT và PATCH gửi thân JSON', () async {
      server.on('PUT', '/api/x', 1);
      server.on('PATCH', '/api/x', 2);
      await server.run(() => ApiClient.put('/api/x', body: {'k': 'v'}));
      expect(server.lastBody, {'k': 'v'});
      await server.run(() => ApiClient.patch('/api/x', body: {'k': 'w'}));
      expect(server.lastBody, {'k': 'w'});
    });

    test('lỗi có message tiếng Anh được dịch và giữ mã', () async {
      server.fail('POST', '/api/x', 400, code: 'BUSINESS', message: 'Invoice is already paid');
      await expectLater(
        server.run(() => ApiClient.post('/api/x')),
        throwsA(isA<ApiException>()
            .having((e) => e.message, 'message', 'Hóa đơn này đã được thanh toán.')
            .having((e) => e.code, 'code', 'BUSINESS')),
      );
    });

    test('lỗi không có message dùng câu theo mã lỗi rồi mới đến mã HTTP', () async {
      server.fail('POST', '/api/code', 400, code: 'FORBIDDEN');
      server.handle('POST', '/api/html', (_) => http.Response('<html>', 502));
      await expectLater(server.run(() => ApiClient.post('/api/code')),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', ApiMessages.forStatus(403))));
      await expectLater(server.run(() => ApiClient.post('/api/html')),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', ApiMessages.forStatus(502))));
    });

    test('sai mật khẩu (401 INVALID_CREDENTIALS) không làm mất phiên', () async {
      server.fail('POST', '/api/public/auth/login', 401, code: 'INVALID_CREDENTIALS');
      await expectLater(server.run(() => ApiClient.post('/api/public/auth/login')), apiError(401));
      expect(ApiClient.accessToken, 'token');
      expect(ApiClient.sessionExpired.value, isFalse);
    });

    test('401 khi đang đăng nhập mà không gia hạn được thì xóa phiên và bật cờ hết hạn', () async {
      server.fail('POST', '/api/x', 401);
      await expectLater(server.run(() => ApiClient.post('/api/x')), apiError(401));
      expect(ApiClient.accessToken, isNull);
      expect(ApiClient.sessionExpired.value, isTrue);
    });
  });

  group('Mất mạng', () {
    test('lỗi socket và ClientException thành lỗi mạng', () async {
      server.handle('POST', '/api/a', (_) => throw const SocketException('down'));
      server.handle('POST', '/api/b', (_) => throw http.ClientException('down'));
      for (final path in ['/api/a', '/api/b']) {
        await expectLater(
          server.run(() => ApiClient.post(path)),
          throwsA(isA<ApiException>()
              .having((e) => e.isNetworkError, 'isNetworkError', isTrue)
              .having((e) => e.message, 'message', ApiMessages.network)),
        );
      }
    });

    test('quá thời gian chờ được đánh dấu isTimeout', () async {
      server.handle('POST', '/api/slow', (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return FakeServer.jsonResponse({});
      });
      await expectLater(
        server.run(() => ApiClient.post('/api/slow', timeout: const Duration(milliseconds: 10))),
        throwsA(isA<ApiException>().having((e) => e.isTimeout, 'isTimeout', isTrue)),
      );
    });

    test('GET mất mạng mà chưa từng tải thì báo chưa có dữ liệu offline', () async {
      server.handle('GET', '/api/never', (_) => throw const SocketException('down'));
      await expectLater(
        server.run(() => ApiClient.get('/api/never')),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', ApiMessages.noOfflineData)),
      );
    });

    test('GET đã tải một lần thì mất mạng vẫn đọc được bản lưu', () async {
      server.on('GET', '/api/copy', [1, 2]);
      await server.run(() => ApiClient.get('/api/copy'));
      server.handle('GET', '/api/copy', (_) => throw const SocketException('down'));
      expect(await server.run(() => ApiClient.get('/api/copy')), [1, 2]);
    });

    test('offlineCache=false thì không dùng bản lưu', () async {
      server.on('GET', '/api/fresh', 1);
      await server.run(() => ApiClient.get('/api/fresh'));
      server.handle('GET', '/api/fresh', (_) => throw const SocketException('down'));
      await expectLater(server.run(() => ApiClient.get('/api/fresh', offlineCache: false)),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', ApiMessages.network)));
    });
  });

  group('Tải tệp và khuôn mặt', () {
    test('getBytes trả đúng byte và nhận mọi kiểu nội dung', () async {
      server.handle('GET', '/api/file', (_) => http.Response.bytes([1, 2, 3], 200));
      expect(await server.run(() => ApiClient.getBytes('/api/file', params: {'m': 3})), [1, 2, 3]);
      expect(server.last.headers['Accept'], '*/*');
      expect(server.lastQuery, {'m': '3'});
    });

    test('getBytes lỗi thì ném ApiException', () async {
      server.fail('GET', '/api/file', 404);
      await expectLater(server.run(() => ApiClient.getBytes('/api/file')), apiError(404));
    });

    test('postMultipart gửi trường và tệp kèm token', () async {
      server.on('POST', '/api/up', {'url': 'u'});
      final data = await server.run(() => ApiClient.postMultipart('/api/up',
          fields: {'note': 'abc'}, files: [http.MultipartFile.fromString('file', 'xin', filename: 'a.txt')]));
      expect(data, {'url': 'u'});
      expect(server.last.headers['content-type'], startsWith('multipart/form-data'));
      expect(server.last.body, contains('abc'));
      expect(server.last.body, contains('a.txt'));
    });

    test('toBase64 mã hóa byte', () {
      expect(ApiClient.toBase64([72, 105]), 'SGk=');
    });

    test('đăng ký khuôn mặt thử đường dẫn dự phòng khi đường dẫn chính lỗi', () async {
      server.on('POST', '/api/faces', {'ok': true});
      final data = await server.run(() => ApiClient.registerFaceVector(userId: 'u', name: 'An', embeddings: [
            [0.1, 0.2]
          ]));
      expect(data, {'ok': true});
      expect(server.requests.map((r) => r.url.path), ['/api/faces/register', '/api/faces']);
      expect(server.lastBody['name'], 'An');
    });

    test('danh sách khuôn mặt đọc từ items, dữ liệu lạ thì báo lỗi', () async {
      server.on('GET', '/api/faces', {
        'items': [
          {'userId': 'a'}
        ]
      });
      expect((await server.run(ApiClient.getFaceVectors)).single['userId'], 'a');
      server.on('GET', '/api/faces', 'sai');
      await expectLater(server.run(ApiClient.getFaceVectors), throwsA(isA<ApiException>()));
    });

    test('xóa khuôn mặt gọi DELETE theo người dùng', () async {
      server.on('DELETE', '/api/faces/u3', null);
      await server.run(() => ApiClient.deleteFaceVector('u3'));
      expect(server.last.method, 'DELETE');
    });
  });

  group('Phiên đăng nhập trên máy', () {
    test('init khôi phục token và lấy userId từ JWT khi chưa lưu', () async {
      SharedPreferences.setMockInitialValues({'access_token': jwt({'sub': 'abc-1'}), 'tenant_id': 't'});
      await ApiClient.init();
      expect(ApiClient.tenantId, 't');
      expect(ApiClient.userId, 'abc-1');
    });

    test('token không phải JWT thì không suy ra được userId', () async {
      SharedPreferences.setMockInitialValues({'access_token': 'x.@@@.y'});
      await ApiClient.init();
      expect(ApiClient.userId, isNull);
    });

    test('đổi người dùng làm tăng số phiên, đăng nhập lại cùng người thì không', () async {
      final before = ApiClient.session;
      await ApiClient.setSession(accessToken: 'a', userId: 'user-7');
      expect(ApiClient.session, before);
      await ApiClient.setSession(accessToken: 'b', userId: 'người-khác');
      expect(ApiClient.session, greaterThan(before));
      expect(ApiClient.tenantId, isNull);
    });

    test('đăng xuất xóa các khóa đã lưu', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_role', 'MANAGER');
      await ApiClient.logout();
      for (final key in ['access_token', 'tenant_id', 'user_id', 'user_role']) {
        expect(prefs.getString(key), isNull, reason: key);
      }
    });
  });

  group('Thông báo lỗi', () {
    test('ApiException nhận status hoặc statusCode và in ra message', () {
      const e = ApiException('lỗi', status: 418);
      expect(e.statusCode, 418);
      expect(e.status, 418);
      expect('$e', 'lỗi');
      expect(e.isNetworkError, isFalse);
    });

    test('mỗi mã HTTP thường gặp có câu riêng', () {
      final messages = [400, 401, 403, 404, 405, 409, 413, 429, 503].map(ApiMessages.forStatus).toSet();
      expect(messages, hasLength(9));
      expect(ApiMessages.forStatus(500), 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau.');
      expect(ApiMessages.forStatus(418), ApiMessages.unknown);
    });

    test('mã lỗi của backend được ánh xạ, mã lạ trả null', () {
      expect(ApiMessages.forCode('NOT_FOUND'), ApiMessages.forStatus(404));
      expect(ApiMessages.forCode('INTERNAL_ERROR'), ApiMessages.forStatus(500));
      expect(ApiMessages.forCode('INVALID_TOKEN'), ApiMessages.sessionExpired);
      expect(ApiMessages.forCode('KHAC'), isNull);
      expect(ApiMessages.forCode(null), isNull);
    });

    test('dịch đủ các kiểu lỗi kiểm tra dữ liệu', () {
      String t(String detail) => translateApiError('amount: $detail', code: 'VALIDATION_ERROR');
      expect(t('must not be null'), 'Số tiền không được để trống');
      expect(t('must be positive'), 'Số tiền phải lớn hơn 0');
      expect(t('must be greater than or equal to 5'), 'Số tiền phải từ 5 trở lên');
      expect(t('size must be between 2 and 8'), 'Số tiền độ dài phải từ 2 đến 8 ký tự');
      expect(t('must be today or later'), 'Số tiền phải từ hôm nay trở đi');
      expect(t('invalid value'), 'Số tiền giá trị không hợp lệ');
    });

    test('lỗi kiểm tra dữ liệu giữ câu tiếng Việt và tên trường lạ', () {
      expect(translateApiError('phone: Số điện thoại sai', code: 'VALIDATION_ERROR'), 'Số điện thoại sai');
      expect(translateApiError('abc: required', code: 'VALIDATION_ERROR'), 'abc không được để trống');
      expect(translateApiError('name hoặc gì đó', code: 'VALIDATION_ERROR'), 'name hoặc gì đó');
    });

    test('không tìm thấy với thực thể lạ giữ tên gốc viết thường', () {
      expect(translateApiError('Widget not found with id: 9'), 'Không tìm thấy widget (mã 9).');
    });

    test('tham số trong mẫu được điền vào câu tiếng Việt', () {
      expect(translateApiError('Floor 9 exceeds motel total floors (4)'),
          'Tầng 9 vượt quá tổng số tầng của khu trọ (4 tầng).');
      expect(translateApiError("Service 'Wifi' already exists in this motel"), 'Dịch vụ "Wifi" đã tồn tại.');
    });

    test('không có message thì theo mã, kể cả khi không có mã', () {
      expect(translateApiError('  ', status: 413), 'Tệp tải lên quá lớn.');
      expect(translateApiError(null, status: 599), contains('Hệ thống'));
      expect(translateApiError(null, status: 418), 'Lỗi kết nối máy chủ (418).');
      expect(translateApiError(null), 'Lỗi kết nối máy chủ.');
    });

    test('errorText đổi mọi loại ngoại lệ thành câu cho người dùng', () {
      expect(errorText(const ApiException('x')), 'x');
      expect(errorText(TimeoutException('t')), ApiMessages.timeout);
      expect(errorText(const SocketException('s')), ApiMessages.network);
      expect(errorText(http.ClientException('c')), ApiMessages.network);
      expect(errorText(Exception('Thiếu ảnh')), 'Thiếu ảnh');
      expect(errorText(StateError('s')), ApiMessages.unknown);
      expect(errorText(const FormatException('f')), ApiMessages.unknown);
      expect(errorText('chuỗi lỗi'), 'chuỗi lỗi');
    });
  });
}
