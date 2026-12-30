import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/payment_service.dart';
import 'package:room_rental_mobile/core/services/settlement_service.dart';

import '../support/fake_server.dart';

TransactionResult _tx({
  int id = 1,
  int? invoiceId = 10,
  num amount = 1500000,
  String? method = 'CASH',
  String status = 'SUCCESS',
  String? ref,
  String? bank,
  String? paidAt = '2026-04-10T10:30:00',
}) =>
    TransactionResult.fromJson({
      'id': id,
      'invoiceId': invoiceId,
      'amount': amount,
      'paymentMethod': method,
      'status': status,
      'transactionRef': ref,
      'bankCode': bank,
      'paidAt': paidAt,
    });

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('SettlementMath', () {
    test('số dư là cọc trừ mọi khoản phải thu', () {
      expect(
        SettlementMath.finalBalance(
            deposit: 3000, currentDebt: 500, proRatedRent: 700, finalUtilities: 300, repairFees: 100),
        1400,
      );
    });

    test('phân biệt hoàn, thu thêm và cân bằng', () {
      expect(SettlementMath.outcomeOf(1000), SettlementOutcome.refund);
      expect(SettlementMath.outcomeOf(-1000), SettlementOutcome.collectMore);
      expect(SettlementMath.outcomeOf(0), SettlementOutcome.even);
      expect(SettlementMath.outcomeOf(0.5), SettlementOutcome.even);
      expect(SettlementMath.outcomeOf(-0.5), SettlementOutcome.even);
    });

    test('tổng phí hư hỏng', () {
      expect(SettlementMath.repairTotal(const []), 0);
      expect(
        SettlementMath.repairTotal(const [DamageItem(itemName: 'a', penaltyFee: 10), DamageItem(itemName: 'b', penaltyFee: 5)]),
        15,
      );
    });

    test('hạng mục có phí cần tên và ảnh', () {
      String? check(DamageItem item) => SettlementMath.validateDamages([item]);
      expect(check(const DamageItem(itemName: '', penaltyFee: 0)), isNull);
      expect(check(const DamageItem(itemName: 'x', penaltyFee: -1)), 'Hạng mục 1: phí không được âm');
      expect(check(const DamageItem(itemName: ' ', penaltyFee: 1)), 'Hạng mục 1: vui lòng nhập tên hư hỏng');
      expect(check(const DamageItem(itemName: 'Cửa', penaltyFee: 1)), contains('ảnh bằng chứng'));
      expect(check(const DamageItem(itemName: 'Cửa', penaltyFee: 1, imageBase64: '')), contains('ảnh bằng chứng'));
      expect(check(const DamageItem(itemName: 'Cửa', penaltyFee: 1, imageBase64: 'abc')), isNull);
    });

    test('chỉ số cuối phải có, không âm và không lùi', () {
      expect(SettlementMath.validateReading('điện', null), 'Vui lòng nhập chỉ số điện cuối');
      expect(SettlementMath.validateReading('nước', -1), 'Chỉ số nước không được âm');
      expect(SettlementMath.validateReading('điện', 90, previous: 100), contains('(100)'));
      expect(SettlementMath.validateReading('điện', 100, previous: 100), isNull);
      expect(SettlementMath.validateReading('điện', 5), isNull);
    });
  });

  group('mô hình tất toán', () {
    test('tổng khoản thu và kết quả', () {
      final c = SettlementCalculation.fromJson({
        'contractId': '4',
        'deposit': '1000',
        'currentDebt': 100,
        'proRatedRent': 200,
        'finalUtilities': 300,
        'repairFees': 900,
        'netAmount': -500,
      });
      expect(c.contractId, 4);
      expect(c.deposit, 1000);
      expect(c.totalCharges, 1500);
      expect(c.outcome, SettlementOutcome.collectMore);
    });

    test('xác nhận đọc hóa đơn và phiếu hoàn nếu có', () {
      final c = SettlementConfirmation.fromJson({
        'contractStatus': 'LIQUIDATED',
        'settlementInvoice': {'id': 8, 'status': 'PAID', 'remainingAmount': 0},
        'refundTransaction': {'amount': 250},
      });
      expect(c.liquidated, isTrue);
      expect(c.settlementInvoiceId, 8);
      expect(c.settlementInvoiceStatus, 'PAID');
      expect(c.refundAmount, 250);
    });

    test('xác nhận không kèm hóa đơn thì để trống', () {
      final c = SettlementConfirmation.fromJson({'contractStatus': 'PENDING_LIQUIDATION'});
      expect(c.liquidated, isFalse);
      expect(c.settlementInvoiceId, isNull);
      expect(c.settlementRemaining, isNull);
      expect(c.refundAmount, isNull);
    });

    test('trạng thái chờ thu thêm và sẵn sàng đóng', () {
      SettlementStatus status(String contract, String? invoice, {int? id = 3}) => SettlementStatus.fromJson(
          {'contractStatus': contract, 'settlementInvoiceStatus': invoice, 'settlementInvoiceId': id});
      expect(status('PENDING_LIQUIDATION', 'PENDING').awaitingExtraPayment, isTrue);
      expect(status('PENDING_LIQUIDATION', 'PENDING').readyToClose, isFalse);
      expect(status('PENDING_LIQUIDATION', 'PAID').readyToClose, isTrue);
      expect(status('PENDING_LIQUIDATION', 'PAID').awaitingExtraPayment, isFalse);
      expect(status('LIQUIDATED', 'PAID').readyToClose, isFalse);
      expect(status('PENDING_LIQUIDATION', 'PENDING', id: null).hasSettlement, isFalse);
    });

    test('DamageItem gửi tên đã cắt khoảng trắng và ảnh nếu có', () {
      expect(const DamageItem(itemName: ' Cửa ', penaltyFee: 2).toJson(), {'itemName': 'Cửa', 'penaltyFee': 2.0});
      expect(const DamageItem(itemName: 'a', penaltyFee: 1, imageBase64: 'x').toJson()['imageUrl'], 'x');
    });
  });

  group('SettlementService', () {
    test('lịch trả phòng bỏ lý do rỗng', () async {
      server.on('POST', '/api/v1/settlements/schedule-moveout', null);
      await server.run(() => SettlementService.scheduleMoveOut(2, moveOutDate: DateTime(2026, 7, 3), reason: ''));
      expect(server.lastBody, {'contractId': 2, 'moveOutDate': '2026-07-03'});
    });

    test('tính thử không tải ảnh thật lên và bỏ hạng mục không phí', () async {
      server.on('POST', '/api/v1/settlements/calculate', {'contractId': 2, 'netAmount': 10});
      final result = await server.run(() => SettlementService.calculate(
            2,
            moveOutDate: DateTime(2026, 7, 3),
            finalElectricReading: 10,
            finalWaterReading: 4,
            damages: const [
              DamageItem(itemName: 'Cửa', penaltyFee: 100, imageBase64: 'anh-rat-dai'),
              DamageItem(itemName: 'Ghế', penaltyFee: 0),
            ],
          ));
      expect(result.outcome, SettlementOutcome.refund);
      expect(server.lastBody['damages'], [
        {'itemName': 'Cửa', 'penaltyFee': 100.0, 'imageUrl': 'pending-upload'}
      ]);
      expect(server.lastBody['finalWaterReading'], 4.0);
    });

    test('xác nhận gửi ảnh thật', () async {
      server.on('POST', '/api/v1/settlements/2/confirm', {'contractStatus': 'LIQUIDATED'});
      await server.run(() => SettlementService.confirm(
            2,
            moveOutDate: DateTime(2026, 7, 3),
            finalElectricReading: 10,
            finalWaterReading: 4,
            damages: const [DamageItem(itemName: 'Cửa', penaltyFee: 1, imageBase64: 'that')],
          ));
      expect((server.lastBody['damages'] as List).single['imageUrl'], 'that');
    });

    test('lấy trạng thái và đóng hợp đồng', () async {
      server.on('GET', '/api/v1/settlements/2', {'contractId': 2, 'settlementTotal': '99'});
      server.on('POST', '/api/v1/settlements/2/finalize', {'contractStatus': 'LIQUIDATED'});
      expect((await server.run(() => SettlementService.getStatus(2))).settlementTotal, 99);
      await server.run(() => SettlementService.finalize(2));
      expect(server.lastBody, {'closeAsBadDebt': false});
      await server.run(() => SettlementService.finalize(2, closeAsBadDebt: true, note: 'nợ xấu'));
      expect(server.lastBody, {'closeAsBadDebt': true, 'note': 'nợ xấu'});
    });
  });

  group('giao dịch', () {
    test('cần đối soát khi chưa gắn hóa đơn', () {
      expect(_tx(invoiceId: 0).invoiceId, isNull);
      expect(_tx(invoiceId: 0).needsReconcile, isTrue);
      expect(_tx(status: 'PENDING_RECONCILE').needsReconcile, isTrue);
      expect(_tx().needsReconcile, isFalse);
    });

    test('trạng thái mặc định là thành công', () {
      final t = TransactionResult.fromJson({'amount': '500'});
      expect(t.status, 'SUCCESS');
      expect(t.amount, 500);
      expect(t.isOverpaid, isFalse);
      expect(t.paidAtDate, isNull);
    });

    test('nhãn hình thức và trạng thái', () {
      expect(paymentMethodLabel('VIETQR'), 'VietQR');
      expect(paymentMethodLabel('CASH'), 'Tiền mặt');
      expect(paymentMethodLabel(null), '-');
      expect(transactionStatusLabel('FAILED'), 'Thất bại');
      expect(transactionStatusLabel('PENDING_RECONCILE'), 'Chờ đối soát');
      expect(transactionStatusLabel('KHAC'), 'KHAC');
    });

    final items = [
      _tx(id: 1, method: 'CASH', ref: 'ABC123', paidAt: '2026-04-01T08:00:00'),
      _tx(id: 2, method: 'VIETQR', bank: 'VCB', invoiceId: 22, amount: 2750000, paidAt: '2026-04-15T23:59:00'),
      _tx(id: 3, method: 'VIETQR', status: 'FAILED', paidAt: null),
    ];
    List<int> ids(List<TransactionResult> r) => r.map((t) => t.id).toList();

    test('lọc theo hình thức và trạng thái', () {
      expect(ids(filterTransactions(items, method: 'VIETQR')), [2, 3]);
      expect(ids(filterTransactions(items, status: 'FAILED')), [3]);
      expect(ids(filterTransactions(items, method: '', status: '')), [1, 2, 3]);
    });

    test('lọc theo khoảng ngày, tính cả ngày cuối', () {
      expect(ids(filterTransactions(items, from: DateTime(2026, 4, 2))), [2]);
      expect(ids(filterTransactions(items, to: DateTime(2026, 4, 15))), [1, 2]);
      expect(ids(filterTransactions(items, to: DateTime(2026, 4, 14))), [1]);
    });

    test('tìm theo mã, ngân hàng, số hóa đơn và số tiền', () {
      expect(ids(filterTransactions(items, query: 'abc')), [1]);
      expect(ids(filterTransactions(items, query: 'vcb')), [2]);
      expect(ids(filterTransactions(items, query: '#22')), [2]);
      expect(ids(filterTransactions(items, query: '2750')), [2]);
      expect(ids(filterTransactions(items, query: '75')), isEmpty);
    });

    test('CSV có tiêu đề và thoát dấu phẩy, ngoặc kép', () {
      final csv = buildTransactionsCsv([_tx(ref: 'a,"b"', bank: 'VCB')]);
      final lines = csv.trim().split('\n');
      expect(lines.first, contains('Mã tham chiếu'));
      expect(lines.last, contains('10/04/2026 10:30'));
      expect(lines.last, contains('"a,""b"""'));
      expect(lines.last, contains('#10'));
    });

    test('mô tả kết quả thanh toán', () {
      expect(describePaymentOutcome(0, 100), 'Nhập số tiền lớn hơn 0.');
      expect(describePaymentOutcome(40000, 100000), contains('còn nợ 60.000đ'));
      expect(describePaymentOutcome(100, 100), 'Hóa đơn chuyển sang Đã thanh toán.');
      expect(describePaymentOutcome(1500000, 500000), contains('tiền thừa 1.000.000đ'));
    });
  });

  group('PaymentService', () {
    test('ghi nhận thủ công làm tròn số tiền', () async {
      server.on('POST', '/api/v1/payments/manual', {'id': 5, 'amount': 101});
      final t = await server.run(
          () => PaymentService.recordManual(invoiceId: 3, amount: 100.6, paymentMethod: 'CASH'));
      expect(server.lastBody, {'invoiceId': 3, 'amount': 101, 'paymentMethod': 'CASH'});
      expect(t!.id, 5);
    });

    test('pay dùng cùng đường dẫn', () async {
      server.on('POST', '/api/v1/payments/manual', null);
      await server.run(() => PaymentService.pay(invoiceId: 3, amount: 10, paymentMethod: 'CASH'));
      expect(server.last.url.path, '/api/v1/payments/manual');
    });

    test('đối soát và danh sách giao dịch', () async {
      server.on('POST', '/api/v1/payments/reconcile', {'id': 7, 'invoiceId': 3});
      server.on('GET', '/api/v1/payments/transactions', {
        'content': [
          {'id': 1, 'amount': 5}
        ],
        'totalElements': 1,
        'totalPages': 1,
      });
      final t = await server.run(() => PaymentService.reconcile(transactionId: 7, invoiceId: 3));
      expect(t!.invoiceId, 3);
      final page = await server.run(() => PaymentService.transactions(invoiceId: 3, page: 1, size: 10));
      expect(page.content.single.amount, 5);
      expect(server.lastQuery, {'invoiceId': '3', 'page': '1', 'size': '10'});
    });

    test('lỗi hóa đơn đã trả được dịch', () async {
      server.fail('POST', '/api/v1/payments/manual', 409, message: 'Invoice is already paid');
      await expectLater(
        server.run(() => PaymentService.recordManual(invoiceId: 3, amount: 1, paymentMethod: 'CASH')),
        throwsA(predicate((e) => '$e' == 'Hóa đơn này đã được thanh toán.')),
      );
    });
  });
}
