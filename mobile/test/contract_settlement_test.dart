import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';

void main() {
  group('tiền cọc mặc định', () {
    test('tính theo % cọc của khu trọ và làm tròn', () {
      expect(ContractService.defaultDeposit(3000000, 50), 1500000);
      expect(ContractService.defaultDeposit(3000000, 0), 0);
      expect(ContractService.defaultDeposit(3333333, 50), 1666667);
    });

    test('khu trọ chưa đặt % thì cọc bằng một tháng tiền phòng', () {
      expect(ContractService.defaultDeposit(3000000, null), 3000000);
    });
  });

  test('đọc hóa đơn tất toán đã xuất', () {
    final r = SettlementCalcResult.fromJson({
      'deposit': 1000000,
      'settlementInvoiceId': 100,
      'totalAmount': 1600000,
      'balanceDeduction': 1000000,
      'remainingAmount': 600000,
      'details': [
        {'description': 'Tiền phòng theo ngày', 'lineTotal': 1500000},
      ],
    });
    expect(r.settlementInvoiceId, 100);
    expect(r.remainingAmount, 600000);
    expect(r.details.single.amount, 1500000);
  });

  test('xác nhận tất toán: còn nợ thì hợp đồng chưa được thanh lý', () {
    final r = SettlementConfirmResult.fromJson({
      'contractStatus': 'PENDING_LIQUIDATION',
      'settlementInvoice': {'remainingAmount': 600000},
      'refundTransaction': null,
    });
    expect(r.awaitingPayment, isTrue);
    expect(r.remainingAmount, 600000);
    expect(r.refundAmount, 0);
  });
}
