import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/meter_reading_service.dart';
import 'package:room_rental_mobile/core/services/resident_service.dart';

import '../support/fake_server.dart';

const meterBase = '/api/v1/meter-readings';

MeterReading reading(String month, double consumption,
        {int roomId = 1, int serviceId = 2, String status = 'APPROVED'}) =>
    MeterReading.fromJson({
      'roomId': roomId,
      'serviceId': serviceId,
      'billingMonth': '$month-01',
      'oldReading': 0,
      'newReading': consumption,
      'status': status,
    });

void main() {
  group('MeterStatus và MeterReading', () {
    test('nhãn trạng thái, không rõ thì là chưa ghi', () {
      expect(MeterStatus.label('APPROVED'), 'Đã duyệt');
      expect(MeterStatus.label('REJECTED'), 'Bị từ chối');
      expect(MeterStatus.label('PENDING'), 'Chờ duyệt');
      expect(MeterStatus.label(null), 'Chưa ghi');
    });

    test('ảnh rỗng và lý do từ chối toàn khoảng trắng coi như không có', () {
      final r = MeterReading.fromJson({'readingImageUrl': '', 'rejectReason': '   '});
      expect(r.imageUrl, isNull);
      expect(r.rejectReason, isNull);
      expect(r.status, 'PENDING');
      expect(r.consumption, isNull);
    });

    test('đọc độ tin cậy, thời điểm tạo và lý do từ chối', () {
      final r = MeterReading.fromJson({
        'imageUrl': 'a.jpg',
        'ocrConfidence': 0.82,
        'createdAt': '2026-05-02T10:00:00',
        'rejectReason': 'Ảnh mờ',
        'status': 'REJECTED',
      });
      expect(r.imageUrl, 'a.jpg');
      expect(r.ocrConfidence, closeTo(82, 0.001));
      expect(r.createdAt, DateTime(2026, 5, 2, 10));
      expect(r.rejectReason, 'Ảnh mờ');
      expect(r.isRejected, isTrue);
    });

    test('consumption server gửi được ưu tiên hơn phép trừ', () {
      final r = MeterReading.fromJson({'oldReading': 10, 'newReading': 20, 'consumption': 7});
      expect(r.consumption, 7);
    });
  });

  group('MeterRules bổ sung', () {
    test('nhận diện dịch vụ điện theo nhiều cách viết', () {
      expect(MeterRules.isElectric('Tiền ĐIỆN'), isTrue);
      expect(MeterRules.isElectric('dien sinh hoat'), isTrue);
      expect(MeterRules.isElectric('Electricity'), isTrue);
      expect(MeterRules.isElectric('Nước'), isFalse);
    });

    test('loại ảnh suy theo đuôi tệp, mặc định là jpeg', () {
      expect(MeterRules.mimeTypeFor('A.PNG'), 'image/png');
      expect(MeterRules.mimeTypeFor('a.webp'), 'image/webp');
      expect(MeterRules.mimeTypeFor('a.heic'), 'image/jpeg');
    });

    test('chuỗi tháng không đúng dạng giữ nguyên', () {
      expect(MeterRules.monthLabel('2026'), '2026');
      expect(MeterRules.shortMonthLabel('2026'), '2026');
      expect(MeterRules.shortMonthLabel('26-07'), 'T7/26');
    });

    test('số âm vẫn nhóm hàng nghìn đúng', () {
      expect(MeterRules.formatReading(-1234.5), '-1.234,5');
    });

    test('không có kỳ trước thì không có trung bình và không báo bất thường', () {
      expect(
        MeterRules.averageConsumption([reading('2026-05', 10)], roomId: 1, serviceId: 2, beforeMonthKey: '2026-05'),
        isNull,
      );
      expect(MeterRules.isHighConsumption(100, null), isFalse);
      expect(MeterRules.isHighConsumption(100, 0), isFalse);
      expect(MeterRules.isHighConsumption(null, 10), isFalse);
    });

    test('trung bình không lẫn phòng khác hoặc dịch vụ khác', () {
      final avg = MeterRules.averageConsumption(
        [reading('2026-01', 10), reading('2026-02', 500, roomId: 9), reading('2026-03', 900, serviceId: 7)],
        roomId: 1,
        serviceId: 2,
        beforeMonthKey: '2026-04',
      );
      expect(avg, 10);
    });

    test('biểu đồ giữ 12 kỳ mới nhất và lọc theo dịch vụ', () {
      final history = [
        for (var m = 1; m <= 12; m++) reading('2025-${m.toString().padLeft(2, '0')}', m.toDouble()),
        reading('2026-01', 13),
        reading('2026-01', 99, serviceId: 5),
      ];
      final points = MeterRules.buildTrend(history, serviceId: 2);
      expect(points, hasLength(12));
      expect(points.first.monthKey, '2025-02');
      expect(points.last.consumption, 13);
    });
  });

  group('MeterReadingApi', () {
    useSignedInSession();
    late FakeServer server;
    setUp(() => server = FakeServer());

    test('list đọc được cả mảng lẫn trang', () async {
      server.on('GET', meterBase, [
        {'id': 1}
      ]);
      expect(await server.run(() => MeterReadingApi.list(roomId: 4)), hasLength(1));
      expect(server.lastQuery, {'roomId': '4', 'page': '0', 'size': '500'});

      server.on('GET', meterBase, {
        'content': [
          {'id': 2},
          {'id': 3}
        ]
      });
      final list = await server.run(() => MeterReadingApi.list(status: 'PENDING'));
      expect(list.map((r) => r.id), [2, 3]);
    });

    test('list trả rỗng khi server trả dữ liệu lạ', () async {
      server.on('GET', meterBase, 'abc');
      expect(await server.run(MeterReadingApi.list), isEmpty);
    });

    test('lấy chỉ số cũ, không có thì null', () async {
      server.on('GET', '$meterBase/rooms/3/old-reading', {'oldReading': '120.5'});
      expect(await server.run(() => MeterReadingApi.oldReading(roomId: 3, serviceId: 2)), 120.5);
      expect(server.lastQuery, {'serviceId': '2'});
      server.on('GET', '$meterBase/rooms/3/old-reading', 5);
      expect(await server.run(() => MeterReadingApi.oldReading(roomId: 3, serviceId: 2)), isNull);
    });

    test('gửi chỉ số kèm ảnh mặc định là jpeg và giờ thao tác', () async {
      server.on('POST', meterBase, {'id': 1, 'status': 'PENDING'});
      await server.run(() => MeterReadingApi.submit(
            roomId: 1,
            serviceId: 2,
            billingMonth: '2026-06-01',
            newReading: 55,
            base64Image: 'AAA',
            performedAt: '2026-06-01T07:00:00',
          ));
      expect(server.lastBody['mimeType'], 'image/jpeg');
      expect(server.lastBody['performedAt'], '2026-06-01T07:00:00');
    });

    test('không có ảnh thì không gửi mimeType', () async {
      server.on('POST', meterBase, {'id': 1});
      await server.run(() =>
          MeterReadingApi.submit(roomId: 1, serviceId: 2, billingMonth: '2026-06-01', newReading: 55));
      expect(server.lastBody.containsKey('mimeType'), isFalse);
      expect(server.lastBody.containsKey('base64Image'), isFalse);
    });

    test('duyệt, từ chối và duyệt hàng loạt gọi đúng đường dẫn', () async {
      server.on('POST', '$meterBase/7/approve', {'id': 7, 'status': 'APPROVED'});
      server.on('POST', '$meterBase/7/reject', {'id': 7, 'status': 'REJECTED'});
      server.on('POST', '$meterBase/bulk-approve', null);
      expect((await server.run(() => MeterReadingApi.approve(7))).isApproved, isTrue);
      expect((await server.run(() => MeterReadingApi.reject(7, 'Mờ'))).isRejected, isTrue);
      expect(server.lastQuery, {'reason': 'Mờ'});
      await server.run(() => MeterReadingApi.bulkApprove([1, 2, 3]));
      expect(server.last.body, '[1,2,3]');
    });

    test('lịch sử phòng chỉ giữ bản đã duyệt, mới nhất trước', () async {
      server.on('GET', '$meterBase/rooms/3/history', [
        {'id': 1, 'billingMonth': '2026-01-01', 'status': 'APPROVED'},
        {'id': 2, 'billingMonth': '2026-03-01', 'status': 'REJECTED'},
        {'id': 3, 'billingMonth': '2026-02-01', 'status': 'APPROVED'},
      ]);
      final list = await server.run(() => MeterReadingApi.history(3));
      expect(list.map((r) => r.id), [3, 1]);
    });
  });

  group('Mô hình cư dân', () {
    test('trạng thái suy từ cờ active khi thiếu status', () {
      expect(ResidentResult.fromJson({'id': 'a', 'active': false}).status, 'INACTIVE');
      expect(ResidentResult.fromJson({'id': 'a'}).active, isTrue);
      expect(ResidentResult.fromJson({'id': 'a', 'email': ''}).email, isNull);
    });

    test('tóm tắt cư dân mặc định chưa có hợp đồng', () {
      final s = ResidentSummary.fromJson({'userId': 'u', 'debtAmount': '10'});
      expect(s.residencyStatus, 'NO_CONTRACT');
      expect(s.contractId, isNull);
      expect(s.hasDebt, isTrue);
      expect(s.accountActive, isTrue);
    });

    test('trang cư dân biết còn trang sau hay không', () {
      ResidentPage<ResidentResult> page(int index) =>
          ResidentPage.fromJson({'content': [], 'page': index, 'totalPages': 3}, ResidentResult.fromJson);
      expect(page(1).hasMore, isTrue);
      expect(page(2).hasMore, isFalse);
    });

    test('không có hợp đồng đang hiệu lực thì currentContract là null', () {
      final o = ResidentOverview.fromJson({
        'contracts': [
          {'id': 1, 'status': 'LIQUIDATED'}
        ]
      });
      expect(o.currentContract, isNull);
      expect(o.canDeactivate, isFalse);
    });

    test('hợp đồng chờ thanh lý vẫn là hợp đồng hiện tại', () {
      final o = ResidentOverview.fromJson({
        'contracts': [
          {'id': 1, 'status': 'EXPIRED'},
          {'id': 2, 'status': 'PENDING_LIQUIDATION', 'primary': true},
        ]
      });
      expect(o.currentContract!.id, 2);
      expect(o.currentContract!.primary, isTrue);
    });

    test('nhật ký đọc tên trường được sửa từ metadata', () {
      final a = ResidentActivityItem.fromJson(
          {'action': 'UPDATE', 'metadata': '{"field": "phone"}', 'oldValue': '1', 'newValue': '2'});
      expect(a.field, 'phone');
      expect(ResidentActivityItem.fromJson({'metadata': '{}'}).field, isNull);
    });

    test('hóa đơn chưa trả xong được đánh dấu unpaid', () {
      expect(ResidentInvoiceItem.fromJson({'status': 'PARTIAL'}).unpaid, isTrue);
      expect(ResidentInvoiceItem.fromJson({'status': 'PENDING'}).unpaid, isTrue);
      expect(ResidentInvoiceItem.fromJson({'status': 'PAID'}).unpaid, isFalse);
    });

    test('yêu cầu sửa chữa đọc ngày tạo và ngày hoàn thành', () {
      final m = ResidentMaintenanceItem.fromJson(
          {'id': '4', 'category': 'PLUMBING', 'createdAt': [2026, 2, 3, 4, 5]});
      expect(m.id, 4);
      expect(m.createdAt, DateTime(2026, 2, 3, 4, 5));
      expect(m.completedAt, isNull);
    });

    test('nhãn hợp đồng để liên kết', () {
      expect(LinkableContract.fromJson({'id': 3, 'roomNumber': '201', 'motelName': 'Z2'}).label, 'Phòng 201 · Z2');
      expect(LinkableContract.fromJson({'id': 3}).label, 'HĐ #3');
    });

    test('kiểm tra họ tên và tuổi quá lớn', () {
      expect(ResidentValidators.fullName(' '), isNotNull);
      expect(ResidentValidators.fullName('A'), 'Họ tên quá ngắn');
      expect(ResidentValidators.fullName('An'), isNull);
      expect(ResidentValidators.dateOfBirth(DateTime(1800), now: DateTime(2026)), 'Ngày sinh chưa hợp lệ');
      expect(ResidentValidators.dateOfBirth(null), isNull);
    });
  });

  group('ResidentService', () {
    useSignedInSession();
    late FakeServer server;
    setUp(() => server = FakeServer());

    const page = {'content': [], 'page': 0, 'size': 20, 'totalElements': 0, 'totalPages': 0};

    test('tìm kiếm cắt khoảng trắng và gửi bộ lọc', () async {
      server.on('GET', '/api/residents/search', page);
      await server.run(() => ResidentService.search(query: ' an ', status: ResidentService.filterDebt));
      expect(server.lastQuery, {'q': 'an', 'status': 'DEBT', 'page': '0', 'size': '20'});
    });

    test('lịch sử gửi khoảng ngày dạng yyyy-MM-dd', () async {
      server.on('GET', '/api/residents/history', page);
      await server.run(() => ResidentService.history(from: DateTime(2026, 1, 5), to: DateTime(2026, 2, 9)));
      expect(server.lastQuery['from'], '2026-01-05');
      expect(server.lastQuery['to'], '2026-02-09');
    });

    test('xem chi tiết, tổng quan và hợp đồng liên kết', () async {
      server.on('GET', '/api/residents/u1', {'userId': 'u1', 'fullName': 'An'});
      server.on('GET', '/api/residents/u1/overview', {'profile': {'userId': 'u1'}, 'totalDebt': 5});
      server.on('GET', '/api/residents/linkable-contracts', [
        {'id': 1},
        {'id': 2}
      ]);
      expect((await server.run(() => ResidentService.get('u1'))).fullName, 'An');
      expect((await server.run(() => ResidentService.overview('u1'))).totalDebt, 5);
      expect(await server.run(ResidentService.linkableContracts), hasLength(2));
    });

    test('tạo cư dân gửi số điện thoại đã bỏ khoảng trắng', () async {
      server.on('POST', '/api/residents', {'userId': 'n'});
      final r = await server.run(() => ResidentService.create(
          fullName: ' Bình ', phone: '098 765 4321', idCardNumber: '012345678901', gender: ' '));
      expect(r.userId, 'n');
      expect(server.lastBody, {'fullName': 'Bình', 'phone': '0987654321', 'idCardNumber': '012345678901'});
    });

    test('cập nhật dùng PATCH và vô hiệu hóa dùng POST', () async {
      server.on('PATCH', '/api/residents/u1', {'userId': 'u1'});
      server.on('POST', '/api/residents/u1/deactivate', null);
      await server.run(() => ResidentService.update('u1', {'notes': 'x'}));
      expect(server.lastBody, {'notes': 'x'});
      await server.run(() => ResidentService.deactivate('u1'));
      expect(server.last.method, 'POST');
    });

    test('buildUpdateBody không gửi gì khi người dùng không sửa', () {
      final original = ResidentResult.fromJson(
          {'userId': 'u', 'phone': '0987654321', 'dateOfBirth': '2000-01-02', 'gender': 'MALE'});
      final body = ResidentService.buildUpdateBody(
        original: original,
        phone: '0987 654 321',
        email: ' ',
        notes: '',
        dateOfBirth: DateTime(2000, 1, 2),
        gender: 'MALE',
      );
      expect(body, isEmpty);
    });
  });
}
