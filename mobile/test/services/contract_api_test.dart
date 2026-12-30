import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';

import '../support/fake_server.dart';

Map<String, dynamic> _contract(int id, {String status = 'ACTIVE', int roomId = 1}) =>
    {'id': id, 'status': status, 'roomId': roomId};

Map<String, dynamic> _page(List<Object> content, {int totalPages = 1}) =>
    {'content': content, 'totalElements': content.length, 'totalPages': totalPages, 'size': 50, 'number': 0};

void main() {
  useSignedInSession(userId: 'user-9');
  late FakeServer server;
  setUp(() => server = FakeServer());

  test('listAll đọc danh sách, dữ liệu không phải mảng thì rỗng', () async {
    server.on('GET', '/api/contracts', [_contract(1), _contract(2)]);
    expect(await server.run(ContractService.listAll), hasLength(2));
    server.on('GET', '/api/contracts', {'la': true});
    expect(await server.run(() => ContractService.listAll()), isNotNull);
  });

  test('listByMotel chỉ gửi bộ lọc được chọn', () async {
    server.on('GET', '/api/contracts/motels/3', _page([_contract(1)]));
    await server.run(() => ContractService.listByMotel(3, status: 'ALL'));
    expect(server.lastQuery, {'page': '0', 'size': '20', 'sort': 'createdAt,desc'});

    await server.run(() => ContractService.listByMotel(3, status: 'ACTIVE', expiring: true, roomId: 8, page: 2));
    expect(server.lastQuery['status'], 'ACTIVE');
    expect(server.lastQuery['expiring'], 'true');
    expect(server.lastQuery['roomId'], '8');
    expect(server.lastQuery['page'], '2');
  });

  test('list lọc theo phòng và trạng thái ngay trên máy', () async {
    server.on('GET', '/api/contracts', [
      _contract(1, roomId: 1),
      _contract(2, roomId: 2),
      _contract(3, roomId: 2, status: 'DRAFT'),
    ]);
    final byRoom = await server.run(() => ContractService.list(roomId: 2));
    expect(byRoom.content.map((c) => c.id), [2, 3]);
    final both = await server.run(() => ContractService.list(roomId: 2, status: 'DRAFT'));
    expect(both.content.single.id, 3);
    expect(both.totalElements, 1);
    final all = await server.run(() => ContractService.list(status: 'ALL'));
    expect(all.content, hasLength(3));
  });

  test('listMine hỏi theo người đang đăng nhập và chỉ giữ hợp đồng hiệu lực', () async {
    server.on('GET', '/api/contracts/resident/user-9', [_contract(1), _contract(2, status: 'LIQUIDATED')]);
    expect((await server.run(ContractService.listMine)).single.id, 1);
    expect(await server.run(() => ContractService.listMine(activeOnly: false)), hasLength(2));
  });

  test('get, getDetail và listActive gọi đúng đường dẫn', () async {
    server.on('GET', '/api/contracts/4', _contract(4));
    server.on('GET', '/api/contracts/4/detail', {'id': 4, 'roomNumber': '201'});
    server.on('GET', '/api/contracts/active', [_contract(4)]);
    expect((await server.run(() => ContractService.get(4))).id, 4);
    expect((await server.run(() => ContractService.getDetail(4))).roomNumber, '201');
    expect((await server.run(ContractService.listActive)).single.id, 4);
  });

  test('roomLabelOf trả tên chung khi không lấy được chi tiết', () async {
    server.on('GET', '/api/contracts/4/detail', {'id': 4, 'roomNumber': '201'});
    expect(await server.run(() => ContractService.roomLabelOf(4)), 'Phòng P.201');
    server.fail('GET', '/api/contracts/5/detail', 403);
    expect(await server.run(() => ContractService.roomLabelOf(5)), 'Phòng của bạn');
  });

  group('buildCreateBody', () {
    Map<String, dynamic> build({String? residentUserId, String? email, List<String> extra = const []}) =>
        ContractService.buildCreateBody(
          roomId: 2,
          residentUserId: residentUserId,
          newResidentFullName: 'An',
          newResidentPhone: '0900000001',
          newResidentIdCard: '079000000001',
          newResidentEmail: email,
          startDate: DateTime(2026, 1, 5),
          endDate: DateTime(2027, 1, 4),
          rentPrice: 2000000,
          depositAmount: 2000000,
          extraResidentIds: extra,
        );

    test('khách có sẵn thì chỉ gửi mã khách', () {
      final body = build(residentUserId: 'r1', email: 'a@b.vn');
      expect(body['primaryResidentUserId'], 'r1');
      expect(body.containsKey('primaryResidentPhone'), isFalse);
      expect(body.containsKey('primaryResidentEmail'), isFalse);
    });

    test('khách mới thì gửi hồ sơ, email rỗng bị bỏ', () {
      final body = build(residentUserId: '', email: '');
      expect(body.containsKey('primaryResidentUserId'), isFalse);
      expect(body['primaryResidentFullName'], 'An');
      expect(body['primaryResidentPhone'], '0900000001');
      expect(body.containsKey('primaryResidentEmail'), isFalse);
      expect(build(email: 'a@b.vn')['primaryResidentEmail'], 'a@b.vn');
    });

    test('ngày dạng yyyy-MM-dd và cọc ở trạng thái chưa thu', () {
      final body = build();
      expect(body['startDate'], '2026-01-05');
      expect(body['endDate'], '2027-01-04');
      expect(body['depositStatus'], 'UNPAID');
      expect(body['billingCycleDay'], 31);
      expect(body['paymentCycleMonths'], 1);
      expect(body.containsKey('residentUserIds'), isFalse);
      expect(build(extra: ['x'])['residentUserIds'], ['x']);
    });
  });

  test('create gửi đúng thân request', () async {
    server.on('POST', '/api/contracts', _contract(10, status: 'DRAFT'));
    final created = await server.run(() => ContractService.create({'roomId': 2}));
    expect(created.status, 'DRAFT');
    expect(server.lastBody, {'roomId': 2});
    expect(server.last.headers['X-Tenant-Id'], 'tenant-1');
    expect(server.last.headers['Authorization'], 'Bearer token');
  });

  test('adjust chỉ gửi trường có giá trị, điều khoản nằm trong metadata', () async {
    server.on('POST', '/api/contracts/1/adjustments', {'id': 3, 'contractId': 1, 'appendixType': 'RENEW'});
    await server.run(() => ContractService.adjust(1,
        type: 'RENEW', reason: 'ở tiếp', newEndDate: DateTime(2028, 2, 1), clause: 'giữ giá'));
    final body = server.lastBody;
    expect(body['newEndDate'], '2028-02-01');
    expect(jsonDecode(body['metadata'] as String), {'clause': 'giữ giá'});
    expect(body.containsKey('newRentPrice'), isFalse);
    expect(body.containsKey('effectiveDate'), isFalse);
    expect(body['applyToCurrentContracts'], isFalse);
  });

  test('collectDeposit mặc định tiền mặt, ghi chú được cắt khoảng trắng', () async {
    server.on('POST', '/api/contracts/1/deposit/collect', _contract(1));
    await server.run(() => ContractService.collectDeposit(1, note: '   '));
    expect(server.lastBody, {'paymentMethod': 'CASH'});
    await server.run(() => ContractService.collectDeposit(1,
        amount: 500, collectedDate: DateTime(2026, 3, 9), paymentMethod: 'BANK_TRANSFER', note: ' đủ '));
    expect(server.lastBody,
        {'amount': 500.0, 'collectedDate': '2026-03-09', 'paymentMethod': 'BANK_TRANSFER', 'note': 'đủ'});
  });

  test('cancel đưa lý do lên query', () async {
    server.on('POST', '/api/contracts/1/cancel', _contract(1, status: 'CANCELED'));
    final result = await server.run(() => ContractService.cancel(1, reason: 'đổi ý'));
    expect(result.status, 'CANCELED');
    expect(server.lastQuery['reason'], 'đổi ý');
  });

  test('tính tất toán gửi hạng mục hư hỏng và đọc bảng kê', () async {
    server.on('POST', '/api/v1/settlements/calculate', {
      'deposit': 3000000,
      'netAmount': -100000,
      'settlementInvoiceId': 12,
      'details': [
        {'description': 'Điện', 'lineTotal': 70000},
        {},
      ],
    });
    final r = await server.run(() => ContractService.calculateSettlement(
          contractId: 1,
          moveOutDate: '2026-05-01',
          finalElectricReading: 120,
          damages: [DamageItemInput(itemName: 'Cửa', penaltyFee: 50000)],
        ));
    expect(server.lastBody['damages'], [
      {'itemName': 'Cửa', 'penaltyFee': 50000.0}
    ]);
    expect(server.lastBody.containsKey('finalWaterReading'), isFalse);
    expect(r.netAmount, -100000);
    expect(r.settlementInvoiceId, 12);
    expect(r.details.first.description, 'Điện');
    expect(r.details.last.amount, 0);
    expect(r.currentDebt, 0);
  });

  test('getSettlement trả null khi chưa có, lỗi khác thì ném ra', () async {
    server.fail('GET', '/api/v1/settlements/contract/1', 404);
    expect(await server.run(() => ContractService.getSettlement(1)), isNull);
    server.fail('GET', '/api/v1/settlements/contract/2', 500);
    await expectLater(server.run(() => ContractService.getSettlement(2)), apiError(500));
  });

  test('xác nhận tất toán cho biết còn phải thu hay không', () async {
    server.on('POST', '/api/v1/settlements/1/confirm', {
      'contractStatus': 'PENDING_LIQUIDATION',
      'settlementInvoice': {'remainingAmount': 250000},
    });
    final waiting = await server.run(() => ContractService.confirmSettlement(contractId: 1, moveOutDate: '2026-05-01'));
    expect(waiting.awaitingPayment, isTrue);
    expect(waiting.remainingAmount, 250000);
    expect(waiting.refundAmount, 0);
  });

  test('getAllAppendices đi hết các trang', () async {
    server.handle('GET', '/api/contracts/1/appendices', (req) {
      final page = int.parse(req.url.queryParameters['page']!);
      return FakeServer.jsonResponse({
        'data': _page([
          {'id': page + 1, 'contractId': 1}
        ], totalPages: 3)
      });
    });
    final all = await server.run(() => ContractService.getAllAppendices(1));
    expect(all.map((a) => a.id), [1, 2, 3]);
  });

  test('getAllAppendices dừng khi trang rỗng', () async {
    server.on('GET', '/api/contracts/1/appendices', _page([], totalPages: 9));
    expect(await server.run(() => ContractService.getAllAppendices(1)), isEmpty);
    expect(server.requests, hasLength(1));
  });

  test('hóa đơn, tệp đính kèm và đường dẫn PDF', () async {
    server.on('GET', '/api/contracts/1/invoices', [
      {'id': 2, 'totalAmount': 10}
    ]);
    server.on('POST', '/api/contracts/1/attachments', {'id': 4, 'appendixType': 'ATTACHMENT'});
    expect((await server.run(() => ContractService.listInvoices(1))).single.totalAmount, 10);
    final file = await server.run(() => ContractService.addAttachment(1, fileName: 'a.jpg', base64Data: 'AAA='));
    expect(file.isAttachment, isTrue);
    expect(server.lastBody, {'fileName': 'a.jpg', 'base64Data': 'AAA='});
    expect(ContractService.pdfEndpoint(6), '/api/contracts/6/pdf');
  });

  test('lỗi nghiệp vụ tiếng Anh được dịch sang tiếng Việt', () async {
    server.fail('POST', '/api/contracts', 409, message: 'Room already has an active contract');
    await expectLater(
      server.run(() => ContractService.create({})),
      throwsA(predicate((e) => '$e' == 'Phòng này đang có hợp đồng còn hiệu lực.')),
    );
  });
}
