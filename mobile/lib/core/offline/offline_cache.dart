import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'offline_store.dart';

/// Bản lưu đọc ra từ máy: dữ liệu đã giải mã và lúc lưu.
class CachedResponse {
  final dynamic data;
  final DateTime savedAt;
  const CachedResponse(this.data, this.savedAt);
}

/// Lưu câu trả lời GET thành công để xem lại khi mất mạng ("xem offline").
///
/// - Khóa gồm người dùng + khu (tenant) + đường dẫn + tham số đã sắp xếp, nên mỗi
///   tài khoản chỉ thấy bản lưu của mình.
/// - Trước khi lưu, bỏ số CCCD, ảnh CCCD và mọi ảnh/tệp nhúng (data:..., chuỗi base64 dài).
/// - Không lưu thông tin chuyển khoản VietQR, dữ liệu khuôn mặt và các API đăng nhập.
/// - Mọi lỗi của bộ nhớ offline đều bị nuốt: không bao giờ làm hỏng một lần gọi API có mạng.
/// - Trên web không dùng (sqflite không chạy trên web).
class OfflineCache {
  OfflineCache._();

  static const maxEntries = 6000;

  static OfflineStore? _store;
  static Map<String, DateTime> _index = {};
  static Future<void>? _opening;

  /// Đã mở được nơi lưu (trên điện thoại) hay chưa.
  static bool get isReady => _store != null;

  /// Mở SQLite trên máy. Gọi nhiều lần vẫn chỉ mở một lần; lỗi thì chạy như không có offline.
  static Future<void> init() {
    if (kIsWeb || _store != null) return Future.value();
    return _opening ??= () async {
      try {
        await useStore(await SqliteOfflineStore.open());
      } catch (e) {
        debugPrint('[OFFLINE] Không mở được bộ nhớ offline: $e');
      } finally {
        _opening = null;
      }
    }();
  }

  /// Dùng một nơi lưu cụ thể (kiểm thử dùng [MemoryOfflineStore]).
  static Future<void> useStore(OfflineStore? store) async {
    _store = store;
    _index = {};
    if (store == null) return;
    try {
      await store.prune(maxEntries);
      _index = await store.index();
    } catch (e) {
      debugPrint('[OFFLINE] Không đọc được danh sách bản lưu: $e');
    }
  }

  // ─── Khóa và những gì không được lưu ───

  static final _neverCache = <RegExp>[
    RegExp(r'/payment-info'), // thông tin chuyển khoản VietQR
    RegExp(r'^/api/faces'), // dữ liệu khuôn mặt
    RegExp(r'^/api(/v1)?/auth'), // đăng nhập, làm mới phiên
  ];

  /// API tìm khách thuê: người dùng có thể gõ số CCCD, mà tham số lại nằm trong khóa lưu.
  static final _textSearch = RegExp(r'^/api/residents/(search|history)$');

  /// Khóa lưu của một lần GET, hoặc null nếu không được lưu (chưa đăng nhập, API cấm lưu, web).
  static String? keyFor(Uri uri, {required String? userId, required String? tenantId}) {
    if (kIsWeb || userId == null || userId.isEmpty) return null;
    if (_neverCache.any((r) => r.hasMatch(uri.path))) return null;
    if (_textSearch.hasMatch(uri.path) && (uri.queryParameters['q'] ?? '').trim().isNotEmpty) return null;
    final params = uri.queryParametersAll.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final query = [
      for (final e in params)
        for (final v in e.value) '${e.key}=$v',
    ].join('&');
    return '$userId|${tenantId ?? '-'}|${uri.path}?$query';
  }

  /// Đã có bản lưu cho khóa này chưa (tra trong bộ nhớ, không chạm đĩa).
  static bool has(String key) => _store != null && _index.containsKey(key);

  /// Lúc lưu của khóa này, null nếu chưa có bản lưu.
  static DateTime? savedAtOf(String key) => _store == null ? null : _index[key];

  // ─── Đọc / ghi ───

  static Future<CachedResponse?> read(String key) async {
    final store = _store;
    if (store == null) return null;
    try {
      final entry = await store.read(key);
      if (entry == null) return null;
      return CachedResponse(jsonDecode(entry.body), entry.savedAt);
    } catch (e) {
      debugPrint('[OFFLINE] Không đọc được bản lưu: $e');
      return null;
    }
  }

  static Future<String?> etagOf(String key) async {
    try {
      return await _store?.etag(key);
    } catch (_) {
      return null;
    }
  }

  /// Máy chủ báo bản lưu vẫn đúng (304): chỉ làm mới giờ lưu.
  static Future<void> touch(String key) async {
    final store = _store;
    if (store == null) return;
    try {
      final now = DateTime.now();
      await store.touch(key, now);
      _index[key] = now;
    } catch (e) {
      debugPrint('[OFFLINE] Không cập nhật được bản lưu: $e');
    }
  }

  static Future<void> write(String key, dynamic data, {String? etag}) async {
    final store = _store;
    if (store == null) return;
    try {
      final now = DateTime.now();
      await store.write(key, jsonEncode(sanitize(data)), now, etag: etag);
      _index[key] = now;
    } catch (e) {
      debugPrint('[OFFLINE] Không lưu được bản offline: $e');
    }
  }

  /// Tệp nhị phân (ảnh). Không đi qua [sanitize] nên nơi gọi phải tự loại ảnh CCCD.
  static Future<Uint8List?> readBytes(String key) async {
    final data = (await read(key))?.data;
    return data is String ? base64Decode(data) : null;
  }

  static Future<void> writeBytes(String key, Uint8List bytes) async {
    final store = _store;
    if (store == null) return;
    try {
      final now = DateTime.now();
      await store.write(key, jsonEncode(base64Encode(bytes)), now);
      _index[key] = now;
    } catch (e) {
      debugPrint('[OFFLINE] Không lưu được ảnh offline: $e');
    }
  }

  /// Xóa toàn bộ bản lưu (khi đăng xuất).
  static Future<void> clear() async {
    _index = {};
    try {
      await _store?.clear();
    } catch (e) {
      debugPrint('[OFFLINE] Không xóa được bản lưu: $e');
    }
  }

  // ─── Lọc dữ liệu nhạy cảm và dữ liệu nặng ───

  static const _droppedKeys = {
    'idCardNumber',
    'idCardFrontUrl',
    'idCardBackUrl',
    'base64Image',
    'imageBase64',
    'embedding',
    'embeddings',
    'password',
    'accessToken',
    'refreshToken',
  };

  /// Mọi khóa nhắc tới CCCD (vd. primaryResidentIdCardNumber).
  static final _idCardKey = RegExp(r'idcard|cccd', caseSensitive: false);

  /// Nội dung tự do trong nhật ký thao tác: che dãy 12 chữ số (số CCCD).
  static const _logValueKeys = {'oldValue', 'newValue'};
  static final _idCardNumber = RegExp(r'(?<!\d)\d{12}(?!\d)');

  static final _base64Like = RegExp(r'^[A-Za-z0-9+/=\r\n_-]+$');

  /// Bản sao của [data] không còn số/ảnh CCCD và ảnh nhúng. Giữ nguyên cấu trúc để
  /// các hàm fromJson vẫn đọc được (trường bị bỏ thành null; ảnh nhúng nằm trong
  /// danh sách thì bỏ hẳn, không để phần tử null).
  static dynamic sanitize(dynamic data) {
    if (data is Map) {
      return {
        for (final e in data.entries)
          e.key.toString(): _isDroppedKey(e.key.toString())
              ? null
              : _logValueKeys.contains(e.key) && e.value is String
                  ? (e.value as String).replaceAll(_idCardNumber, '•' * 12)
                  : sanitize(e.value),
      };
    }
    if (data is List) {
      return [
        for (final v in data)
          if (!(v is String && _isEmbeddedFile(v))) sanitize(v),
      ];
    }
    if (data is String && _isEmbeddedFile(data)) return null;
    return data;
  }

  static bool _isDroppedKey(String key) => _droppedKeys.contains(key) || _idCardKey.hasMatch(key);

  static bool _isEmbeddedFile(String s) {
    if (s.startsWith('data:')) return true;
    return s.length > 1000 && _base64Like.hasMatch(s);
  }
}

/// Đánh dấu các request chạy ngầm (tải sẵn): chạy trong [run] thì không bật, không
/// tắt banner; chỉ ghi nhận vào [wentOffline] là đã mất mạng.
class OfflineQuiet {
  static final Object _zoneKey = Object();

  bool wentOffline = false;

  /// Bản lưu mới hơn mức này thì dùng luôn, không hỏi máy chủ. Null: luôn hỏi.
  Duration? reuseFor;

  /// Dấu của zone đang chạy, null nếu là request bình thường.
  static OfflineQuiet? get current => Zone.current[_zoneKey] as OfflineQuiet?;

  Future<T> run<T>(Future<T> Function() body) => runZoned(body, zoneValues: {_zoneKey: this});
}

/// Trạng thái "đang xem bản lưu offline" cho banner.
///
/// [savedAt] = null khi dữ liệu trên màn hình đến từ máy chủ; khác null khi ít nhất
/// một màn hình đang hiện bản lưu, giữ thời điểm lưu cũ nhất trong số đó.
class OfflineStatus {
  OfflineStatus._();

  static final savedAt = ValueNotifier<DateTime?>(null);

  /// Thật sự không tới được máy chủ: chỉ khi này mới khóa các nút cần mạng. Mạng chậm thì
  /// màn hình hiện bản lưu ([savedAt] khác null) nhưng giá trị này vẫn là false.
  static final disconnected = ValueNotifier<bool>(false);

  /// Lần gần nhất một màn hình được trả bản lưu.
  static DateTime? _lastServed;

  /// Số lần máy chủ đã trả lời. Đếm thay vì so giờ, vì hai mốc sát nhau có thể trùng giờ.
  static int _replies = 0;
  static int get replies => _replies;

  /// [slow]: hiện bản lưu vì máy chủ trả lời chậm, chưa biết có mất mạng hay không.
  static void showingCache(DateTime time, {bool slow = false}) {
    if (!slow) disconnected.value = true;
    _lastServed = DateTime.now();
    final current = savedAt.value;
    if (current == null || time.isBefore(current)) savedAt.value = time;
  }

  /// Máy chủ vừa trả lời: mở lại các nút, còn banner giữ nguyên vì màn hình vẫn hiện bản lưu.
  static void reached() {
    _replies++;
    disconnected.value = false;
  }

  /// Request chậm cuối cùng cũng hỏng. Bỏ qua nếu sau khi nó bắt đầu ([repliesAtStart]) máy chủ
  /// đã trả lời request khác, hoặc không còn màn hình nào hiện bản lưu.
  static void lost({required int repliesAtStart}) {
    if (savedAt.value == null || _replies != repliesAtStart) return;
    disconnected.value = true;
  }

  /// Dữ liệu đã đến từ máy chủ. Có [requestStartedAt] thì chỉ tắt banner khi request đó
  /// bắt đầu sau lần trả bản lưu gần nhất (request cũ trả về muộn không nói lên là đã có mạng).
  /// Không có tham số thì luôn tắt.
  static void backOnline({DateTime? requestStartedAt}) {
    final served = _lastServed;
    if (requestStartedAt != null && served != null && requestStartedAt.isBefore(served)) return;
    _lastServed = null;
    disconnected.value = false;
    if (savedAt.value != null) savedAt.value = null;
  }
}
