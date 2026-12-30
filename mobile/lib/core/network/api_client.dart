import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../offline/face_store.dart';
import '../offline/gate_scans.dart';
import '../offline/local_cipher.dart';
import '../offline/offline_answers.dart';
import '../offline/offline_cache.dart';
import '../offline/outbox.dart';
import 'api_exception.dart';
import 'error_messages.dart';

export 'api_exception.dart';

const _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');

class ApiClient {
  static String get baseUrl {
    if (_configuredBaseUrl.isNotEmpty) {
      return _configuredBaseUrl.replaceFirst(RegExp(r'/$'), '');
    }
    if (kIsWeb) return 'http://localhost:8080';
    if (Platform.isAndroid) return 'http://10.0.2.2:8080';
    return 'http://localhost:8080';
  }

  static const String _tenantHeader = 'X-Tenant-Id';
  static const String _offlineOwnerKey = 'offline_cache_owner';
  static const String _refreshTokenKey = 'refresh_token';
  static const Duration _timeout = Duration(seconds: 30);

  /// Đã có bản lưu offline thì chỉ chờ chừng này rồi hiện bản lưu (mạng yếu).
  /// Request vẫn chạy tiếp; xong thì bản lưu được cập nhật cho lần sau.
  static Duration offlineFallbackTimeout = const Duration(seconds: 5);

  static String? _accessToken;

  /// Dùng để tự gia hạn phiên khi [_accessToken] hết hạn (xem [_renew]).
  static String? _refreshToken;
  static Future<bool>? _renewing;
  static String? _tenantId;
  static String? _userId;
  static int _session = 0;

  /// Tăng mỗi khi phiên kết thúc hoặc máy đổi tài khoản, để việc đang chạy dở
  /// (tải sẵn, request chậm) biết mình thuộc phiên cũ.
  static int get session => _session;

  /// Phiên bị máy chủ từ chối (hết hạn) chứ không phải người dùng tự đăng xuất: để giao
  /// diện nhắc đăng nhập lại, vì gửi ngầm và tải sẵn không hiện lỗi nào.
  static final sessionExpired = ValueNotifier<bool>(false);

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _tenantId = prefs.getString('tenant_id');
    _userId = prefs.getString('user_id');
    _userId ??= _userIdFromToken(_accessToken);
    final sealed = prefs.getString(_refreshTokenKey);
    _refreshToken = sealed == null ? null : await LocalCipher.shared.decrypt(sealed);
    await OfflineCache.init();
    await Outbox.init();
    await Outbox.refresh();
  }

  static Future<void> setSession({
    required String accessToken,
    String? refreshToken,
    String? tenantId,
    String? userId,
  }) async {
    _tenantId = tenantId;
    _userId = userId;
    sessionExpired.value = false;
    await _saveTokens(accessToken, refreshToken);
    final prefs = await SharedPreferences.getInstance();
    if (tenantId != null) {
      await prefs.setString('tenant_id', tenantId);
    } else {
      await prefs.remove('tenant_id');
    }
    if (userId != null && userId.isNotEmpty) {
      await prefs.setString('user_id', userId);
    } else {
      await prefs.remove('user_id');
    }
    // Máy chuyển sang tài khoản khác: bỏ bản lưu của người trước.
    final owner = ApiClient.userId;
    final previousOwner = prefs.getString(_offlineOwnerKey);
    if (owner != null && owner.isNotEmpty && previousOwner != owner) {
      _session++;
      await OfflineCache.clear();
      await FaceStore.clear();
      await prefs.setString(_offlineOwnerKey, owner);
    }
    await Outbox.refresh();
  }

  static Future<void> _saveTokens(String accessToken, String? refreshToken) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', accessToken);
    String? sealed;
    if (refreshToken != null) {
      try {
        sealed = await LocalCipher.shared.encrypt(refreshToken);
      } catch (e) {
        // Máy không giữ được khóa: không ghi bản rõ, chỉ tự gia hạn được đến khi tắt app.
        debugPrint('[SESSION] Không lưu được mã gia hạn: $e');
      }
      // Đã đăng xuất hoặc đổi phiên trong lúc mã hóa thì không ghi lại.
      if (_refreshToken != refreshToken) return;
    }
    if (sealed != null) {
      await prefs.setString(_refreshTokenKey, sealed);
    } else {
      await prefs.remove(_refreshTokenKey);
    }
  }

  /// Gửi request cần đăng nhập. Phiên hết hạn (401) thì tự gia hạn rồi gửi lại một lần;
  /// máy chủ từ chối ngay ở lớp xác thực nên lần đầu chưa có tác dụng gì.
  /// [send] phải tạo request mới (kèm header mới) mỗi lần được gọi.
  static Future<http.Response> _authed(
    String endpoint,
    Future<http.Response> Function() send,
  ) async {
    final token = _accessToken;
    final session = _session;
    final response = await send();
    if (response.statusCode != 401 ||
        token == null ||
        token.isEmpty ||
        endpoint.startsWith('/api/public/')) {
      return response;
    }
    // Request khác có thể vừa gia hạn xong: chỉ cần gửi lại với token mới.
    final renewed = _session == session && (_accessToken != token || await _renew());
    // Đã đăng xuất hoặc đổi tài khoản trong lúc chờ: không đụng tới phiên mới.
    if (_session != session) {
      throw const ApiException(ApiMessages.sessionExpired, statusCode: 401);
    }
    return renewed ? await send() : response;
  }

  /// Nhiều request cùng hết hạn thì chỉ gia hạn một lần. false: máy chủ từ chối, phải đăng
  /// nhập lại. Mất mạng hoặc máy chủ lỗi thì ném ra và giữ nguyên phiên.
  static Future<bool> _renew() {
    final running = _renewing;
    if (running != null) return running;
    late final Future<bool> renewal;
    renewal = _requestRenewal().whenComplete(() {
      if (identical(_renewing, renewal)) _renewing = null;
    });
    return _renewing = renewal;
  }

  static Future<bool> _requestRenewal() async {
    final refreshToken = _refreshToken;
    if (refreshToken == null) return false;
    final session = _session;
    // Không kèm Authorization: token cũ đã hết hạn sẽ bị chặn trước khi tới API gia hạn.
    final response = await _send(() => _postRefreshToken('refresh', refreshToken));
    if (_session != session) return false;
    if (response.statusCode == 401 || response.statusCode == 403) return false;
    if (response.statusCode < 200 || response.statusCode >= 300) throw _errorFrom(response);
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final data = decoded is Map ? decoded['data'] : null;
    final accessToken = data is Map ? data['accessToken'] : null;
    if (accessToken is! String || accessToken.isEmpty) throw const ApiException(ApiMessages.unknown);
    final next = (data as Map)['refreshToken'];
    await _saveTokens(accessToken, next is String && next.isNotEmpty ? next : refreshToken);
    return true;
  }

  static Future<http.Response> _postRefreshToken(String action, String refreshToken) => http.post(
        Uri.parse('$baseUrl/api/public/auth/$action'),
        headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({'refreshToken': refreshToken}),
      );

  /// Người dùng tự đăng xuất: xóa phiên và toàn bộ bản lưu offline trên máy.
  static Future<void> logout() async {
    sessionExpired.value = false;
    final refreshToken = _refreshToken;
    if (refreshToken != null) {
      // Hủy phiên trên máy chủ nếu có mạng. Không chờ: mất mạng vẫn đăng xuất được ngay.
      _postRefreshToken('logout', refreshToken).then((_) {}, onError: (_) {}).ignore();
    }
    await _clearSession();
    // Bản lưu offline có dữ liệu khách thuê, hóa đơn: không để lại cho người dùng sau.
    await OfflineCache.clear();
    await FaceStore.clear();
    await GateScans.forgetOwner();
    OfflineStatus.backOnline();
  }

  static Future<void> _clearSession() async {
    _session++;
    _accessToken = null;
    _refreshToken = null;
    _renewing = null;
    _tenantId = null;
    _userId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove(_refreshTokenKey);
    await prefs.remove('tenant_id');
    await prefs.remove('user_id');
    await prefs.remove('user_role');
    await prefs.remove('user_fullname');
    // Chỉ làm trống danh sách đang hiện; mục chờ gửi vẫn nằm trên máy. Để cuối cùng cho
    // việc đọc cơ sở dữ liệu không làm chậm việc xóa token.
    await Outbox.refresh();
  }

  static String? get accessToken => _accessToken;
  static String? get tenantId => _tenantId;
  static String? get userId => _userId ?? _userIdFromToken(_accessToken);

  static String? _userIdFromToken(String? token) {
    if (token == null || token.isEmpty) return null;
    try {
      final parts = token.split('.');
      if (parts.length < 2) return null;
      var payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      switch (payload.length % 4) {
        case 2:
          payload += '==';
          break;
        case 3:
          payload += '=';
          break;
      }
      final decoded = jsonDecode(utf8.decode(base64.decode(payload)));
      if (decoded is Map<String, dynamic>) {
        final sub = decoded['sub'] ?? decoded['userId'];
        if (sub != null && sub.toString().isNotEmpty) return sub.toString();
      }
    } catch (_) {}
    return null;
  }

  static Map<String, String> _buildHeaders([Map<String, String>? extra]) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (_accessToken != null && _accessToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${_accessToken!}';
    }
    if (_tenantId != null && _tenantId!.isNotEmpty) {
      headers[_tenantHeader] = _tenantId!;
    }
    if (extra != null) headers.addAll(extra);
    return headers;
  }

  /// 502/503/504 có thể do proxy trả thay máy chủ nên không tính là đã có mạng.
  static void _noteReached(http.Response response) {
    if (!const {502, 503, 504}.contains(response.statusCode)) OfflineStatus.reached();
  }

  static dynamic _processResponse(http.Response response) {
    final status = response.statusCode;
    _noteReached(response);

    if (status == 401) {
      final err = _errorFrom(response);
      // Sai tài khoản/mật khẩu khi đăng nhập cũng trả 401: hiện đúng câu của backend,
      // không báo nhầm "hết phiên". Chưa đăng nhập thì cũng không có phiên để xóa.
      final hadSession = _accessToken != null && _accessToken!.isNotEmpty;
      if (err.code == 'INVALID_CREDENTIALS' || !hadSession) throw err;
      // Hết phiên: giữ bản lưu offline (khóa đã theo người dùng) để đăng nhập lại vẫn xem được.
      _clearSession();
      sessionExpired.value = true;
      // Về trang đăng nhập thì không còn màn nào hiện bản lưu: tắt banner.
      if (OfflineQuiet.current == null) OfflineStatus.backOnline();
      throw ApiException(ApiMessages.sessionExpired, statusCode: 401, code: err.code);
    }

    if (status >= 200 && status < 300) {
      if (response.body.isEmpty) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
        return decoded['data'];
      }
      return decoded;
    }

    throw _errorFrom(response);
  }

  /// Đọc câu lỗi backend gửi về (đã là tiếng Việt). Nếu không có câu, hoặc đó là
  /// lỗi mặc định của Spring/proxy (chỉ có trường `error` tiếng Anh như "Not Found"),
  /// thì dùng câu tiếng Việt theo mã lỗi / mã HTTP.
  static ApiException _errorFrom(http.Response response) {
    final status = response.statusCode;
    String? message;
    String? code;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final m = decoded['message'];
        if (m is String && m.trim().isNotEmpty) message = m.trim();
        final c = decoded['code'];
        if (c is String) code = c;
      }
    } catch (_) {}
    return ApiException(
      message != null
          ? translateApiError(message, status: status, code: code)
          : ApiMessages.forCode(code) ?? ApiMessages.forStatus(status),
      statusCode: status,
      code: code,
    );
  }

  /// Gửi request, đổi lỗi mạng/hết giờ (tiếng Anh của Dart) thành câu tiếng Việt.
  /// Lỗi loại này có [ApiException.isNetworkError] = true.
  static Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration timeout = _timeout,
  }) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw const ApiException(ApiMessages.timeout, isNetworkError: true, isTimeout: true);
    } on SocketException {
      throw const ApiException(ApiMessages.network, isNetworkError: true);
    } on HandshakeException {
      throw const ApiException(ApiMessages.network, isNetworkError: true);
    } on http.ClientException {
      throw const ApiException(ApiMessages.network, isNetworkError: true);
    }
  }

  /// GET có bản lưu offline: thành công thì lưu lại; mất mạng hoặc quá giờ thì trả bản lưu
  /// (và bật banner offline). Máy chủ trả lỗi (4xx, 5xx) thì vẫn báo lỗi, không dùng bản lưu.
  /// [offlineCache] = false cho dữ liệu phải luôn mới (vd. kiểm tra đã thanh toán chưa).
  static Future<dynamic> get(
    String endpoint, {
    Map<String, String>? headers,
    Map<String, dynamic>? params,
    bool offlineCache = true,
  }) async {
    var uri = Uri.parse('$baseUrl$endpoint');
    if (params != null && params.isNotEmpty) {
      uri = uri.replace(
        queryParameters: params.map((k, v) => MapEntry(k, v.toString())),
      );
    }
    final key = offlineCache ? OfflineCache.keyFor(uri, userId: userId, tenantId: _tenantId) : null;
    final hasCopy = key != null && OfflineCache.has(key);
    final quiet = OfflineQuiet.current;
    // Danh sách có lọc/tìm/phân trang: mất mạng thì tự lọc trên danh sách đầy đủ đã tải sẵn.
    String? keyOf(Uri u) => OfflineCache.keyFor(u, userId: userId, tenantId: _tenantId);
    final canAnswer = offlineCache && quiet == null && OfflineAnswers.canAnswer(uri, keyOf);
    final reuseFor = quiet?.reuseFor;
    if (reuseFor != null && hasCopy) {
      final savedAt = OfflineCache.savedAtOf(key);
      if (savedAt != null && DateTime.now().difference(savedAt) < reuseFor) {
        final copy = await OfflineCache.read(key);
        if (copy != null) return copy.data;
      }
    }
    final startedAt = DateTime.now();
    final repliesAtStart = OfflineStatus.replies;
    final session = _session;
    // Chỉ lượt tải sẵn mới hỏi theo ETag: bản lưu đã bỏ CCCD nên không trả cho màn hình khi đang có mạng.
    final etag = quiet != null && hasCopy ? await OfflineCache.etagOf(key) : null;
    final request = _authed(
      endpoint,
      () => http.get(
        uri,
        headers: _buildHeaders({...?headers, if (etag != null) 'If-None-Match': etag}),
      ),
    );

    http.Response response;
    try {
      response = await _send(() => request, timeout: hasCopy || canAnswer ? offlineFallbackTimeout : _timeout);
    } on ApiException catch (e) {
      if (e.isNetworkError) quiet?.wentOffline = true;
      if (!e.isNetworkError || (key == null && !canAnswer)) rethrow;
      if (hasCopy || canAnswer) {
        // Mạng chậm: request có thể xong sau đó, khi ấy cập nhật bản lưu cho lần sau.
        // Đã đăng xuất hoặc đổi tài khoản trong lúc chờ thì bỏ, không ghi lại dữ liệu của người trước.
        request.then((r) {
          _noteReached(r);
          if (key == null || _session != session || _accessToken == null) return;
          if (r.statusCode == 304) {
            OfflineCache.touch(key);
          } else if (r.statusCode >= 200 && r.statusCode < 300) {
            OfflineCache.write(key, _processResponse(r), etag: r.headers['etag']);
          }
        }, onError: (_) {}).ignore();
        // Chờ thêm cho đủ thời gian thường lệ mà vẫn hỏng thì mới coi là mất mạng.
        if (e.isTimeout && quiet == null) {
          _send(() => request, timeout: _timeout - offlineFallbackTimeout).then((_) {}, onError: (Object late) {
            if (_session == session && late is ApiException && late.isNetworkError) {
              OfflineStatus.lost(repliesAtStart: repliesAtStart);
            }
          }).ignore();
        }
      }
      var copy = key == null ? null : await OfflineCache.read(key);
      final answer = canAnswer ? await OfflineAnswers.answer(uri, keyOf) : null;
      if (answer != null && (copy == null || answer.savedAt.isAfter(copy.savedAt))) copy = answer;
      if (copy == null) {
        throw const ApiException(ApiMessages.noOfflineData, isNetworkError: true);
      }
      if (quiet == null) OfflineStatus.showingCache(copy.savedAt, slow: e.isTimeout);
      return copy.data;
    }

    if (etag != null && key != null && response.statusCode == 304) {
      final copy = await OfflineCache.read(key);
      if (copy != null) {
        if (_session == session && _accessToken != null) await OfflineCache.touch(key);
        return copy.data;
      }
      // Bản lưu không đọc được nữa: tải lại đầy đủ.
      response = await _send(() => http.get(uri, headers: _buildHeaders(headers)));
    }

    final data = _processResponse(response);
    if (quiet == null) OfflineStatus.backOnline(requestStartedAt: startedAt);
    if (key != null && _session == session && _accessToken != null) {
      await OfflineCache.write(key, data, etag: response.headers['etag']);
    }
    return data;
  }

  static Future<dynamic> post(
    String endpoint, {
    dynamic body,
    Map<String, String>? headers,
    Map<String, dynamic>? params,
    Duration timeout = _timeout,
  }) async {
    var uri = Uri.parse('$baseUrl$endpoint');
    if (params != null && params.isNotEmpty) {
      uri = uri.replace(
        queryParameters: params.map((k, v) => MapEntry(k, v.toString())),
      );
    }
    final response = await _authed(
      endpoint,
      () => _send(
        () => http.post(
          uri,
          headers: _buildHeaders(headers),
          body: body != null ? jsonEncode(body) : null,
        ),
        timeout: timeout,
      ),
    );
    return _processResponse(response);
  }

  static Future<dynamic> put(
    String endpoint, {
    dynamic body,
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');
    final response = await _authed(
      endpoint,
      () => _send(() => http.put(
            uri,
            headers: _buildHeaders(headers),
            body: body != null ? jsonEncode(body) : null,
          )),
    );
    return _processResponse(response);
  }

  static Future<dynamic> patch(
    String endpoint, {
    dynamic body,
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');
    final response = await _authed(
      endpoint,
      () => _send(() => http.patch(
            uri,
            headers: _buildHeaders(headers),
            body: body != null ? jsonEncode(body) : null,
          )),
    );
    return _processResponse(response);
  }

  static Future<dynamic> delete(
    String endpoint, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse('$baseUrl$endpoint');
    final response = await _authed(
      endpoint,
      () => _send(() => http.delete(uri, headers: _buildHeaders(headers))),
    );
    return _processResponse(response);
  }

  /// POST multipart/form-data (upload ảnh). [files] gửi dưới field [fileField].
  static Future<dynamic> postMultipart(
    String endpoint, {
    Map<String, String>? fields,
    List<http.MultipartFile>? files,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    // MultipartFile chỉ đọc được một lần: giữ sẵn bytes để gửi lại được sau khi gia hạn phiên.
    final parts = [
      for (final file in files ?? const <http.MultipartFile>[])
        (file: file, bytes: await file.finalize().toBytes()),
    ];
    final response = await _authed(endpoint, () => _send(() async {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl$endpoint'));
      // Content-Type (kèm boundary) do MultipartRequest tự đặt.
      request.headers.addAll(_buildHeaders()..remove('Content-Type'));
      if (fields != null) request.fields.addAll(fields);
      for (final part in parts) {
        request.files.add(http.MultipartFile.fromBytes(
          part.file.field,
          part.bytes,
          filename: part.file.filename,
          contentType: part.file.contentType,
        ));
      }
      return http.Response.fromStream(await request.send());
    }, timeout: timeout));
    return _processResponse(response);
  }

  /// Tải dữ liệu nhị phân (vd. file PDF hợp đồng). Trả về bytes thô.
  static Future<List<int>> getBytes(
    String endpoint, {
    Map<String, dynamic>? params,
  }) async {
    var uri = Uri.parse('$baseUrl$endpoint');
    if (params != null && params.isNotEmpty) {
      uri = uri.replace(
        queryParameters: params.map((k, v) => MapEntry(k, v.toString())),
      );
    }
    final response = await _authed(
      endpoint,
      () => _send(() => http.get(uri, headers: _buildHeaders({'Accept': '*/*'}))),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Tái dùng cách đọc thông báo lỗi JSON của backend (kể cả 401).
      _processResponse(response);
    }
    return response.bodyBytes;
  }

  /// Chuyển bytes ảnh thành chuỗi base64 để gửi lên các API nhận ảnh dạng base64
  /// (vd. OCR đồng hồ, OCR CCCD).
  static String toBase64(List<int> bytes) => base64Encode(bytes);

  static Future<dynamic> registerFaceVector({
    required String userId,
    required String name,
    required List<List<double>> embeddings,
  }) async {
    final payload = {
      'userId': userId,
      'name': name,
      'embeddings': embeddings,
    };

    try {
      return await post('/api/faces/register', body: payload);
    } on Exception {
      return await post('/api/faces', body: payload);
    }
  }

  static Future<void> deleteFaceVector(String userId) async {
    await delete('/api/faces/$userId');
  }

  /// Mọi lỗi đều ném ra: trả danh sách rỗng sẽ khiến các mẫu đang lưu trên máy bị xóa.
  static Future<List<Map<String, dynamic>>> getFaceVectors() async {
    final response = await get('/api/faces');
    final list = response is Map ? (response['items'] ?? response['data']) : response;
    if (list is! List) throw const ApiException(ApiMessages.unknown);
    return list.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }
}

