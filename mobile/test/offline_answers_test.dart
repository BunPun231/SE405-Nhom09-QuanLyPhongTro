import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/core/network/api_client.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/core/offline/offline_images.dart';
import 'package:room_rental_mobile/core/offline/offline_store.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';
import 'package:room_rental_mobile/core/services/invoice_service.dart';
import 'package:room_rental_mobile/core/services/meter_reading_service.dart';
import 'package:room_rental_mobile/core/services/motel_service.dart';
import 'package:room_rental_mobile/core/services/resident_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Máy chủ giả: trả [rows] theo trang; tắt [online] thì mọi request đều mất mạng.
class _Server {
  _Server(this.rows);
  final Map<String, List<Map<String, dynamic>>> rows;
  bool online = true;
  int calls = 0;

  Future<T> use<T>(Future<T> Function() f) => http.runWithClient(
      f,
      () => MockClient((req) async {
            calls++;
            if (!online) throw const SocketException('offline');
            if (req.url.path.endsWith('.jpg')) return http.Response.bytes([1, 2, 3], 200);
            final all = rows[req.url.path] ?? const [];
            final size = int.parse(req.url.queryParameters['size'] ?? '20');
            final page = int.parse(req.url.queryParameters['page'] ?? '0');
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'data': {
                    'content': all.skip(page * size).take(size).toList(),
                    'number': page,
                    'page': page,
                    'size': size,
                    'totalElements': all.length,
                    'totalPages': (all.length / size).ceil(),
                  }
                })),
                200,
                headers: {'content-type': 'application/json'});
          }));
}

String _date(int daysFromNow) {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day + daysFromNow).toIso8601String().substring(0, 10);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineCache.useStore(MemoryOfflineStore());
    await ApiClient.logout();
    await ApiClient.setSession(accessToken: 't', tenantId: 'tenant-1', userId: 'u1');
  });
  tearDown(() => OfflineCache.useStore(null));

  Map<String, dynamic> invoice(int id, {int room = 1, String status = 'PAID', String? month = '2026-12-01', String type = 'MONTHLY'}) => {
        'id': id, 'roomId': room, 'status': status, 'billingMonth': month, 'invoiceType': type,
        'createdAt': '2026-11-15T08:00:00Z', 'totalAmount': 1, 'paidAmount': 0,
      };

  test('hóa đơn: lọc trạng thái, kỳ, phòng, khu trên danh sách đã lưu', () async {
    final s = _Server({
      '/api/v1/invoices': [
        invoice(5, status: 'PENDING'),
        invoice(4, room: 2),
        invoice(3, status: 'PENDING', month: '2026-11-01'),
        invoice(2, room: 9, month: null, type: 'SETTLEMENT'),
      ],
      '/api/motels/1/rooms': [{'id': 1}, {'id': 2}],
    });
    await s.use(() => InvoiceService.list(size: 100));
    await s.use(() => RoomService.list(1, size: 500));
    s.online = false;
    Future<List<int>> ids({String? status, String? month, int? room, int? motel}) => s.use(() async =>
        (await InvoiceService.list(status: status, billingMonth: month, roomId: room, motelId: motel, size: 20))
            .content.map((i) => i.id).toList());
    expect(await ids(), [5, 4, 3, 2]);
    expect(await ids(status: 'PENDING'), [5, 3]);
    expect(await ids(status: 'PENDING', month: '2026-12'), [5]);
    expect(await ids(month: '2026-11'), [3, 2], reason: 'hóa đơn tất toán tính theo tháng lập');
    expect(await ids(room: 2), [4]);
    expect(await ids(motel: 1), [5, 4, 3]);
    await expectLater(ids(motel: 8), throwsA(isA<ApiException>()), reason: 'chưa biết phòng của khu này');
    expect(OfflineStatus.savedAt.value, isNotNull);
  });

  test('cắt trang giống máy chủ; bản gốc thiếu trang thì không trả danh sách thiếu', () async {
    final s = _Server({'/api/v1/invoices/me': [for (var i = 0; i < 130; i++) invoice(i)]});
    await s.use(() => InvoiceService.listMine(size: 100));
    s.online = false;
    await expectLater(s.use(() => InvoiceService.listMine(status: 'PAID')), throwsA(isA<ApiException>()));
    s.online = true;
    await s.use(() => InvoiceService.listMine(page: 1, size: 100));
    s.online = false;
    final page = await s.use(() => InvoiceService.listMine(status: 'PAID', page: 6));
    expect([page.number, page.totalPages, page.totalElements], [6, 7, 130]);
    expect(page.content.map((i) => i.id), [for (var i = 120; i < 130; i++) i]);
  });

  test('khách thuê: lọc và tìm offline, chữ tìm không bị lưu', () async {
    Map<String, dynamic> person(String id, String name, String living, {num debt = 0, String account = 'ACTIVE'}) => {
          'userId': id, 'fullName': name, 'phone': '09010000$id', 'residencyStatus': living,
          'debtAmount': debt, 'accountStatus': account,
        };
    final s = _Server({
      '/api/residents/search': [
        person('01', 'Lê Cường', 'LIVING', debt: 5),
        person('02', 'Ngô Phương', 'PENDING'),
        person('03', 'Hoàng Em', 'NO_CONTRACT', account: 'INACTIVE'),
      ],
    });
    await s.use(() => ResidentService.search(size: 100));
    s.online = false;
    Future<List<String>> ids({String q = '', String status = 'ALL'}) async =>
        (await s.use(() => ResidentService.search(query: q, status: status))).content.map((r) => r.userId).toList();
    expect(await ids(status: 'LIVING'), ['01']);
    expect(await ids(status: 'PENDING'), ['02', '03']);
    expect(await ids(status: 'DEBT'), ['01']);
    expect(await ids(status: 'INACTIVE'), ['03']);
    expect(await ids(q: 'cường'), ['01']);
    expect(await ids(q: '0901 000002'), ['02']);
  });

  test('hợp đồng: phòng, trạng thái, sắp hết hạn', () async {
    Map<String, dynamic> c(int id, int room, String status, int days) =>
        {'id': id, 'roomId': room, 'status': status, 'endDate': _date(days)};
    final s = _Server({
      '/api/contracts/motels/1': [c(1, 1, 'ACTIVE', 30), c(2, 1, 'LIQUIDATED', 5), c(3, 2, 'ACTIVE', 31), c(4, 2, 'ACTIVE', -1)],
    });
    await s.use(() => ContractService.listByMotel(1, size: 100));
    s.online = false;
    Future<List<int>> ids({int? room, String? status, bool expiring = false}) async => (await s.use(
            () => ContractService.listByMotel(1, roomId: room, status: status, expiring: expiring)))
        .content.map((r) => r.id).toList();
    expect(await ids(room: 1), [1, 2]);
    expect(await ids(room: 1, status: 'ACTIVE'), [1]);
    expect(await ids(expiring: true), [1]);
  });

  test('lịch sử chỉ số và giao dịch của một hóa đơn', () async {
    Map<String, dynamic> m(int id, int room, String status) => {
          'id': id, 'roomId': room, 'serviceId': 1, 'status': status, 'billingMonth': '2026-1$id-01', 'newReading': id,
        };
    final s = _Server({
      '/api/v1/meter-readings': [m(0, 1, 'APPROVED'), m(1, 1, 'PENDING'), m(2, 2, 'APPROVED')],
      '/api/v1/payments/transactions': [{'id': 1, 'invoiceId': 3}, {'id': 2, 'invoiceId': 4}],
    });
    await s.use(() => MeterReadingApi.list(size: 2000));
    await s.use(() => PaymentService.transactions(size: 100));
    s.online = false;
    expect((await s.use(() => MeterReadingApi.history(1))).map((r) => r.id), [0]);
    expect((await s.use(() => PaymentService.transactions(invoiceId: 4, size: 20))).content.map((t) => t.id), [2]);
  });

  test('có mạng thì luôn hỏi máy chủ, không dùng bản tự lọc', () async {
    final s = _Server({'/api/v1/invoices': [invoice(1)]});
    await s.use(() => InvoiceService.list(size: 100));
    s.rows['/api/v1/invoices'] = [invoice(2)];
    expect((await s.use(() => InvoiceService.list(status: 'PAID'))).content.single.id, 2);
    expect(OfflineStatus.savedAt.value, isNull);
  });

  test('ảnh đã tải thì xem lại được khi mất mạng, đăng xuất là mất', () async {
    final s = _Server({});
    const url = 'https://img.test/a.jpg';
    await s.use(() => OfflineImages.prefetch(url));
    s.online = false;
    expect(await s.use(() => OfflineImages.load(url)), [1, 2, 3]);
    await ApiClient.logout();
    await ApiClient.setSession(accessToken: 't', tenantId: 'tenant-1', userId: 'u1');
    await expectLater(s.use(() => OfflineImages.load(url)), throwsA(isA<SocketException>()));
  });

  test('tải sẵn dùng lại bản còn mới, không gửi request thừa', () async {
    final s = _Server({'/api/v1/invoices': [invoice(1)]});
    await s.use(() => InvoiceService.list());
    final quiet = OfflineQuiet()..reuseFor = const Duration(minutes: 15);
    await quiet.run(() => s.use(() => InvoiceService.list()));
    expect(s.calls, 1);
  });
}
