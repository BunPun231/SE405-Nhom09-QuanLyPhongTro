import 'dart:math';

import 'offline_cache.dart';

/// Tự trả lời các danh sách có lọc, tìm kiếm hoặc phân trang khi mất mạng.
///
/// Mỗi bộ lọc là một đường dẫn khác nhau nên không thể tải sẵn hết. Thay vào đó
/// [OfflinePrefetch] tải trọn danh sách không lọc ("bản gốc"), còn ở đây lọc và cắt trang
/// trên bản gốc theo đúng quy tắc của máy chủ. Bản gốc thiếu trang nào thì coi như không
/// có dữ liệu, không trả một danh sách thiếu.
class OfflineAnswers {
  OfflineAnswers._();

  /// Cỡ trang của bản gốc (máy chủ giới hạn 100 với danh sách khách thuê).
  static const pageSize = 100;
  static const roomPageSize = 500;
  static const readingPageSize = 2000;
  static const roomReadingPageSize = 500;

  static final _contractsOfMotel = RegExp(r'^/api/contracts/motels/[^/]+$');
  static final _roomsOfMotel = RegExp(r'^/api/motels/[^/]+/rooms$');
  static final _readingHistory = RegExp(r'^/api/v1/meter-readings/rooms/([^/]+)/history$');

  /// Có bản gốc để trả lời [uri] không (chỉ tra trong bộ nhớ).
  static bool canAnswer(Uri uri, String? Function(Uri) keyOf) {
    if (uri.path == '/api/v1/invoices/balances') {
      return _balanceIds(uri).any((id) => _has(keyOf(_balanceUri(uri, id))));
    }
    return _bases(uri).any((b) => _has(keyOf(b.page(0))));
  }

  static Future<CachedResponse?> answer(Uri uri, String? Function(Uri) keyOf) async {
    if (uri.path == '/api/v1/invoices/balances') return _balances(uri, keyOf);
    for (final base in _bases(uri)) {
      final all = await _readAll(base, keyOf);
      if (all == null) continue;
      final keep = await _filter(uri, keyOf);
      if (keep == null) return null;
      final rows = all.rows.where(keep).toList();
      if (_readingHistory.hasMatch(uri.path)) return CachedResponse(rows, all.savedAt);
      if (all.first == null) return CachedResponse(rows, all.savedAt); // API trả thẳng mảng
      final size = max(1, int.tryParse(uri.queryParameters['size'] ?? '') ?? 20);
      final number = max(0, int.tryParse(uri.queryParameters['page'] ?? '') ?? 0);
      return CachedResponse({
        ...all.first!,
        'content': rows.skip(number * size).take(size).toList(),
        'totalElements': rows.length,
        'totalPages': (rows.length / size).ceil(),
        'size': size,
        'number': number,
        'page': number,
      }, all.savedAt);
    }
    return null;
  }

  // ─── Bản gốc của từng danh sách ───

  static List<_Base> _bases(Uri uri) {
    final path = uri.path;
    final q = uri.queryParameters;
    _Base at(String p, int size, [Map<String, String> extra = const {}]) =>
        _Base(uri.replace(path: p, queryParameters: const {}), {...extra, 'size': '$size'});

    switch (path) {
      case '/api/v1/invoices':
      case '/api/v1/invoices/me':
      case '/api/v1/payments/transactions':
      case '/api/v1/admin/managers':
        return [at(path, pageSize)];
      case '/api/residents/search':
        return [at(path, pageSize, const {'q': '', 'status': 'ALL'})];
      case '/api/residents/history':
        return [at(path, pageSize, const {'q': ''})];
      case '/api/motels':
        return [at(path, pageSize)];
      case '/api/v1/meter-readings':
        return [
          at(path, readingPageSize),
          if (q['roomId'] != null) at(path, roomReadingPageSize, {'roomId': q['roomId']!}),
        ];
    }
    if (_contractsOfMotel.hasMatch(path)) return [at(path, pageSize, const {'sort': 'createdAt,desc'})];
    if (_roomsOfMotel.hasMatch(path)) return [at(path, roomPageSize)];
    final history = _readingHistory.firstMatch(path);
    if (history != null) {
      const readings = '/api/v1/meter-readings';
      return [at(readings, readingPageSize), at(readings, roomReadingPageSize, {'roomId': history[1]!})];
    }
    return const [];
  }

  static bool _has(String? key) => key != null && OfflineCache.has(key);

  static Future<_Rows?> _readAll(_Base base, String? Function(Uri) keyOf) async {
    final rows = <Map<String, dynamic>>[];
    Map<String, dynamic>? first;
    DateTime? savedAt;
    var total = 1;
    for (var page = 0; page < total; page++) {
      final key = keyOf(base.page(page));
      final copy = _has(key) ? await OfflineCache.read(key!) : null;
      if (copy == null) return null;
      if (savedAt == null || copy.savedAt.isBefore(savedAt)) savedAt = copy.savedAt;
      final data = copy.data;
      if (data is List) {
        rows.addAll(data.whereType<Map<String, dynamic>>());
        break;
      }
      if (data is! Map<String, dynamic>) return null;
      first ??= data;
      rows.addAll((data['content'] as List? ?? const []).whereType<Map<String, dynamic>>());
      total = (data['totalPages'] as num?)?.toInt() ?? 1;
    }
    return _Rows(rows, first, savedAt!);
  }

  // ─── Quy tắc lọc (giống máy chủ) ───

  static Future<bool Function(Map<String, dynamic>)?> _filter(Uri uri, String? Function(Uri) keyOf) async {
    final path = uri.path;
    final q = uri.queryParameters;
    String? param(String name) {
      final v = q[name]?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    bool same(Map<String, dynamic> row, String field, String? want) => want == null || '${row[field]}' == want;
    final status = param('status');
    final roomId = param('roomId');

    switch (path) {
      case '/api/v1/invoices':
      case '/api/v1/invoices/me':
        final month = param('billingMonth');
        final motelId = param('motelId');
        Set<String>? rooms;
        if (motelId != null) {
          // Hóa đơn không ghi khu trọ: tra theo phòng của khu.
          final base = _bases(uri.replace(path: '/api/motels/$motelId/rooms', queryParameters: const {})).first;
          final list = await _readAll(base, keyOf);
          if (list == null) return null;
          rooms = {for (final r in list.rows) '${r['id']}'};
        }
        return (r) =>
            same(r, 'status', status) &&
            same(r, 'roomId', roomId) &&
            (rooms == null || rooms.contains('${r['roomId']}')) &&
            (month == null || _invoiceMonth(r) == month.substring(0, min(7, month.length)));
      case '/api/v1/payments/transactions':
        return (r) => same(r, 'invoiceId', param('invoiceId'));
      case '/api/v1/admin/managers':
        final text = param('search')?.toLowerCase();
        return (r) => same(r, 'status', status) && (text == null || _matches(r, text));
      case '/api/residents/search':
        final text = param('q')?.toLowerCase();
        return (r) => _residentStatus(r, status) && (text == null || _matches(r, text));
      case '/api/residents/history':
        final text = param('q')?.toLowerCase();
        final from = param('from');
        final to = param('to');
        return (r) {
          final out = '${r['checkOutDate'] ?? ''}'.split('T').first;
          if ((from != null || to != null) && out.isEmpty) return false;
          return (from == null || out.compareTo(from) >= 0) &&
              (to == null || out.compareTo(to) <= 0) &&
              (text == null || _matches(r, text));
        };
      case '/api/v1/meter-readings':
        return (r) => same(r, 'roomId', roomId) && same(r, 'status', status);
    }
    final history = _readingHistory.firstMatch(path);
    if (history != null) return (r) => same(r, 'roomId', history[1]) && r['status'] == 'APPROVED';
    if (_contractsOfMotel.hasMatch(path)) {
      // Máy chủ ưu tiên: theo phòng (kèm trạng thái), rồi sắp hết hạn, rồi trạng thái.
      if (roomId == null && q['expiring'] == 'true') return _expiring;
      return (r) => same(r, 'roomId', roomId) && same(r, 'status', status);
    }
    return (_) => true;
  }

  /// Kỳ của hóa đơn (yyyy-MM). Hóa đơn tất toán không có kỳ thì lấy tháng lập.
  static String? _invoiceMonth(Map<String, dynamic> r) {
    final month = r['billingMonth']?.toString();
    if (month != null && month.length >= 7) return month.substring(0, 7);
    if (r['invoiceType'] != 'SETTLEMENT') return null;
    final created = DateTime.tryParse('${r['createdAt'] ?? ''}')?.toLocal();
    return created == null ? null : _day(created).substring(0, 7);
  }

  static bool _expiring(Map<String, dynamic> r) {
    final end = '${r['endDate'] ?? ''}'.split('T').first;
    if (r['status'] != 'ACTIVE' || end.isEmpty) return false;
    final now = DateTime.now();
    return end.compareTo(_day(now)) >= 0 && end.compareTo(_day(DateTime(now.year, now.month, now.day + 30))) <= 0;
  }

  static bool _residentStatus(Map<String, dynamic> r, String? status) {
    final living = r['residencyStatus'];
    switch (status) {
      case null:
      case 'ALL':
        return true;
      case 'INACTIVE':
        return r['accountStatus'] == 'INACTIVE';
      case 'DEBT':
        return ((r['debtAmount'] as num?) ?? 0) > 0;
      case 'PENDING':
        return living == 'PENDING' || living == 'NO_CONTRACT';
      default:
        return living == status;
    }
  }

  static bool _matches(Map<String, dynamic> r, String text) =>
      '${r['fullName'] ?? ''}'.toLowerCase().contains(text) ||
      '${r['email'] ?? ''}'.toLowerCase().contains(text) ||
      '${r['phone'] ?? ''}'.contains(text.replaceAll(RegExp(r'[\s.-]'), ''));

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // ─── Số dư nhiều khách: ghép từ số dư từng khách ───

  static List<String> _balanceIds(Uri uri) =>
      (uri.queryParameters['residentIds'] ?? '').split(',').where((s) => s.isNotEmpty).toList();

  static Uri _balanceUri(Uri uri, String id) =>
      uri.replace(path: '/api/v1/invoices/balance/$id', queryParameters: const {});

  static Future<CachedResponse?> _balances(Uri uri, String? Function(Uri) keyOf) async {
    final result = <String, dynamic>{};
    DateTime? savedAt;
    for (final id in _balanceIds(uri)) {
      final key = keyOf(_balanceUri(uri, id));
      final copy = _has(key) ? await OfflineCache.read(key!) : null;
      if (copy == null) continue;
      result[id] = copy.data;
      if (savedAt == null || copy.savedAt.isBefore(savedAt)) savedAt = copy.savedAt;
    }
    return savedAt == null ? null : CachedResponse(result, savedAt);
  }
}

class _Base {
  final Uri uri;
  final Map<String, String> params;
  const _Base(this.uri, this.params);

  Uri page(int number) => uri.replace(queryParameters: {...params, 'page': '$number'});
}

class _Rows {
  final List<Map<String, dynamic>> rows;

  /// Trang đầu của bản gốc, null nếu API trả thẳng mảng.
  final Map<String, dynamic>? first;
  final DateTime savedAt;
  const _Rows(this.rows, this.first, this.savedAt);
}
