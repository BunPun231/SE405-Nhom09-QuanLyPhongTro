import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';

ContractInvoiceSummary _invoice(String status, {double paid = 0, double remaining = 0}) =>
    ContractInvoiceSummary.fromJson(
        {'id': 1, 'status': status, 'paidAmount': paid, 'remainingAmount': remaining});

void main() {
  group('ContractResult.fromJson', () {
    test('đọc đủ các trường', () {
      final c = ContractResult.fromJson({
        'id': 7,
        'contractCode': 'HD-007',
        'tenantId': 't1',
        'roomId': 3,
        'primaryResidentUserId': 'u9',
        'startDate': '2026-01-01',
        'endDate': '2026-12-31',
        'rentPrice': 2500000,
        'depositAmount': 2500000,
        'depositStatus': 'PAID',
        'status': 'ACTIVE',
        'billingCycleDay': 5,
        'paymentCycleMonths': 3,
        'residentUserIds': ['a', 'b'],
      });
      expect(c.id, 7);
      expect(c.roomId, 3);
      expect(c.rentPrice, 2500000);
      expect(c.billingCycleDay, 5);
      expect(c.paymentCycleMonths, 3);
      expect(c.residentUserIds, ['a', 'b']);
      expect(c.displayCode, 'HD-007');
    });

    test('số gửi dạng chuỗi vẫn đọc được', () {
      final c = ContractResult.fromJson({'id': '7', 'roomId': '3', 'rentPrice': '1500000.5', 'depositAmount': 'abc'});
      expect(c.id, 7);
      expect(c.roomId, 3);
      expect(c.rentPrice, 1500000.5);
      expect(c.depositAmount, 0);
    });

    test('thiếu trường thì dùng giá trị mặc định', () {
      final c = ContractResult.fromJson({'id': 4});
      expect(c.status, 'DRAFT');
      expect(c.depositStatus, 'UNPAID');
      expect(c.tenantId, '');
      expect(c.billingCycleDay, isNull);
      expect(c.residentUserIds, isNull);
      expect(c.displayCode, 'HĐ-4');
    });
  });

  group('ContractAppendixResult', () {
    ContractAppendixResult appendix(String? metadata, {String type = 'MANUAL_CLAUSE'}) =>
        ContractAppendixResult.fromJson({'id': 1, 'contractId': 2, 'appendixType': type, 'metadata': metadata});

    test('ưu tiên appendixType, thiếu thì lấy type', () {
      expect(ContractAppendixResult.fromJson({'type': 'RENEW'}).type, 'RENEW');
      expect(ContractAppendixResult.fromJson({'appendixType': 'RENEW', 'type': 'X'}).type, 'RENEW');
    });

    test('metadata JSON cho ra lý do, ngày mới và điều khoản', () {
      final a = appendix(jsonEncode({'reason': 'Gia hạn', 'newEndDate': '2027-01-01', 'clause': 'Không nuôi chó'}));
      expect(a.reason, 'Gia hạn');
      expect(a.newEndDate, '2027-01-01');
      expect(a.clause, 'Không nuôi chó');
    });

    test('metadata bị mã hóa JSON hai lần vẫn đọc được', () {
      final a = appendix(jsonEncode(jsonEncode({'reason': 'x'})));
      expect(a.reason, 'x');
    });

    test('metadata là chữ thường thì coi là ghi chú', () {
      final a = appendix('ghi chú tay');
      expect(a.meta, {'note': 'ghi chú tay'});
      expect(a.clause, 'ghi chú tay');
    });

    test('metadata rỗng thì không có gì', () {
      expect(appendix(null).meta, isEmpty);
      expect(appendix('   ').meta, isEmpty);
    });

    test('phân loại thu cọc, đính kèm và điều chỉnh', () {
      expect(appendix(null, type: 'DEPOSIT_COLLECTED').isDepositRecord, isTrue);
      expect(appendix(null, type: 'ATTACHMENT').isAttachment, isTrue);
      expect(appendix(null, type: 'DEPOSIT_COLLECTED').isAmendment, isFalse);
      expect(appendix(null, type: 'ATTACHMENT').isAmendment, isFalse);
      expect(appendix(null, type: 'RENEW').isAmendment, isTrue);
    });
  });

  group('ContractDetailResult', () {
    test('đọc tên phòng, khu và dịch vụ, bỏ phần tử sai kiểu', () {
      final d = ContractDetailResult.fromJson({
        'id': 5,
        'motelId': '2',
        'roomNumber': 101,
        'motelName': 'PND',
        'serviceItems': [
          {'name': 'Điện'},
          'rác',
        ],
        'appendicesCount': 2,
      });
      expect(d.motelId, 2);
      expect(d.roomNumber, '101');
      expect(d.motelName, 'PND');
      expect(d.serviceItems, hasLength(1));
      expect(d.appendicesCount, 2);
      expect(d.residentUserIds, isEmpty);
      expect(d.displayCode, 'HĐ-5');
    });
  });

  group('hóa đơn của hợp đồng', () {
    test('còn nợ khi chưa trả hoặc trả một phần và còn số dư', () {
      expect(_invoice('PENDING', remaining: 100).isOutstanding, isTrue);
      expect(_invoice('PARTIAL', paid: 50, remaining: 50).isOutstanding, isTrue);
      expect(_invoice('PENDING').isOutstanding, isFalse);
      expect(_invoice('VOID', remaining: 100).isOutstanding, isFalse);
      expect(_invoice('PAID', remaining: 100).isOutstanding, isFalse);
    });

    test('có thanh toán khi đã trả đủ hoặc trả một phần', () {
      expect(_invoice('PAID').hasPayment, isTrue);
      expect(_invoice('PARTIAL', paid: 1).hasPayment, isTrue);
      expect(_invoice('PENDING').hasPayment, isFalse);
    });
  });

  group('ContractRules.validateTerms', () {
    final start = DateTime(2026, 1, 1);
    final end = DateTime(2026, 12, 31);
    String? check({DateTime? s, DateTime? e, double? rent = 1, double? deposit = 1}) =>
        ContractRules.validateTerms(start: s, end: e, rent: rent, deposit: deposit).error;

    test('hợp lệ', () {
      final result = ContractRules.validateTerms(start: start, end: end, rent: 1000, deposit: 1000);
      expect(result.ok, isTrue);
    });

    test('thiếu ngày', () {
      expect(check(e: end), 'Vui lòng chọn ngày bắt đầu');
      expect(check(s: start), 'Vui lòng chọn ngày kết thúc');
    });

    test('ngày kết thúc phải sau ngày bắt đầu, không tính giờ', () {
      expect(check(s: end, e: start), 'Ngày kết thúc phải sau ngày bắt đầu');
      expect(check(s: DateTime(2026, 1, 1, 8), e: DateTime(2026, 1, 1, 20)), 'Ngày kết thúc phải sau ngày bắt đầu');
      expect(check(s: start, e: DateTime(2026, 1, 2)), isNull);
    });

    test('giá thuê và tiền cọc phải dương', () {
      expect(check(s: start, e: end, rent: null), 'Giá thuê phải lớn hơn 0');
      expect(check(s: start, e: end, rent: 0), 'Giá thuê phải lớn hơn 0');
      expect(check(s: start, e: end, deposit: null), 'Tiền cọc phải lớn hơn 0');
      expect(check(s: start, e: end, deposit: -5), 'Tiền cọc phải lớn hơn 0');
    });
  });

  group('ContractRules ngày tháng', () {
    test('cộng tháng giữ ngày, lùi về cuối tháng khi không có ngày đó', () {
      expect(ContractRules.addMonths(DateTime(2026, 1, 15), 2), DateTime(2026, 3, 15));
      expect(ContractRules.addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(ContractRules.addMonths(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
      expect(ContractRules.addMonths(DateTime(2026, 11, 30), 3), DateTime(2027, 2, 28));
      expect(ContractRules.addMonths(DateTime(2026, 6, 10), 12), DateTime(2027, 6, 10));
    });

    test('số tháng chỉ tính tháng tròn', () {
      expect(ContractRules.durationMonths(DateTime(2026, 1, 1), DateTime(2027, 1, 1)), 12);
      expect(ContractRules.durationMonths(DateTime(2026, 1, 15), DateTime(2026, 3, 14)), 1);
      expect(ContractRules.durationMonths(DateTime(2026, 5, 1), DateTime(2026, 1, 1)), 0);
    });

    test('ngày chốt đầu tiên nằm trong tháng hoặc sang tháng sau', () {
      expect(ContractRules.firstBillingDate(DateTime(2026, 3, 3), 5), DateTime.utc(2026, 3, 5));
      expect(ContractRules.firstBillingDate(DateTime(2026, 3, 5), 5), DateTime.utc(2026, 3, 5));
      expect(ContractRules.firstBillingDate(DateTime(2026, 3, 6), 5), DateTime.utc(2026, 4, 5));
    });

    test('ngày chốt 31 hiểu là ngày cuối tháng', () {
      expect(ContractRules.firstBillingDate(DateTime(2026, 2, 10), 31), DateTime.utc(2026, 2, 28));
      expect(ContractRules.firstBillingDate(DateTime(2026, 12, 31), 31), DateTime.utc(2026, 12, 31));
    });

    test('vào đúng đầu kỳ thì không tính lẻ ngày', () {
      expect(ContractRules.proRatedFirstRent(start: DateTime(2026, 3, 1), rent: 3000000), isNull);
      expect(ContractRules.proRatedFirstRent(start: DateTime(2026, 3, 6), rent: 3000000, billingCycleDay: 5), isNull);
    });

    test('vào giữa kỳ thì tính theo ngày ở, chia 30, làm tròn nghìn', () {
      final r = ContractRules.proRatedFirstRent(start: DateTime(2026, 3, 22), rent: 3000000)!;
      expect(r.days, 10);
      expect(r.amount, 1000000);
      expect(r.until, DateTime.utc(2026, 3, 31));
      final odd = ContractRules.proRatedFirstRent(start: DateTime(2026, 3, 25), rent: 2000000)!;
      expect(odd.days, 7);
      expect(odd.amount, 467000);
    });
  });

  group('sắp hết hạn và quá hạn', () {
    final today = DateTime(2026, 6, 1);

    test('sắp hết hạn là còn từ 0 đến 30 ngày', () {
      expect(ContractRules.isExpiringSoon('ACTIVE', '2026-06-01', today: today), isTrue);
      expect(ContractRules.isExpiringSoon('ACTIVE', '2026-07-01', today: today), isTrue);
      expect(ContractRules.isExpiringSoon('ACTIVE', '2026-07-02', today: today), isFalse);
      expect(ContractRules.isExpiringSoon('ACTIVE', '2026-05-31', today: today), isFalse);
    });

    test('chỉ hợp đồng đang hiệu lực mới xét', () {
      expect(ContractRules.isExpiringSoon('DRAFT', '2026-06-10', today: today), isFalse);
      expect(ContractRules.isExpired('LIQUIDATED', '2020-01-01', today: today), isFalse);
    });

    test('quá hạn khi ngày kết thúc trước hôm nay', () {
      expect(ContractRules.isExpired('ACTIVE', '2026-05-31', today: today), isTrue);
      expect(ContractRules.isExpired('ACTIVE', '2026-06-01', today: today), isFalse);
    });

    test('ngày sai định dạng thì không báo', () {
      expect(ContractRules.isExpiringSoon('ACTIVE', '', today: today), isFalse);
      expect(ContractRules.isExpired('ACTIVE', 'xx', today: today), isFalse);
    });
  });

  group('nhãn tiếng Việt', () {
    test('trạng thái hợp đồng', () {
      const expected = {
        'ACTIVE': 'Đang hiệu lực',
        'DRAFT': 'Chờ thu cọc',
        'PENDING_LIQUIDATION': 'Chờ tất toán',
        'LIQUIDATED': 'Đã thanh lý',
        'CANCELED': 'Đã hủy',
        'CANCELLED': 'Đã hủy',
        'LA': 'LA',
      };
      expected.forEach((code, label) => expect(ContractRules.statusLabel(code), label, reason: code));
    });

    test('trạng thái cọc', () {
      const expected = {'UNPAID': 'Chờ thu', 'PAID': 'Đã thu', 'REFUNDED': 'Đã hoàn', 'DEDUCTED': 'Đã khấu trừ', 'Z': 'Z'};
      expected.forEach((code, label) => expect(ContractRules.depositLabel(code), label, reason: code));
    });

    test('loại phụ lục', () {
      const expected = {
        'RENEW': 'Gia hạn',
        'PRICE_CHANGE': 'Điều chỉnh giá thuê',
        'MANUAL_CLAUSE': 'Bổ sung điều khoản',
        'MOVE_OUT_NOTICE': 'Báo trả phòng',
        'DEPOSIT_COLLECTED': 'Thu tiền cọc',
        'ATTACHMENT': 'Tệp đính kèm',
        'KHAC': 'KHAC',
      };
      expected.forEach((code, label) => expect(ContractRules.appendixLabel(code), label, reason: code));
    });

    test('hình thức thanh toán', () {
      expect(ContractRules.paymentMethodLabel('CASH'), 'Tiền mặt');
      expect(ContractRules.paymentMethodLabel('BANK_TRANSFER'), 'Chuyển khoản');
      expect(ContractRules.paymentMethodLabel(null), '—');
      expect(ContractRules.paymentMethodLabel('MOMO'), 'MOMO');
    });
  });

  group('lý do không được hủy hợp đồng', () {
    test('trạng thái đã kết thúc hoặc đang tất toán', () {
      for (final s in ['CANCELED', 'CANCELLED', 'LIQUIDATED', 'PENDING_LIQUIDATION']) {
        expect(ContractRules.cancelBlockReason(s, const []), isNotNull, reason: s);
      }
    });

    test('đã có hóa đơn thanh toán thì phải tất toán', () {
      expect(ContractRules.cancelBlockReason('ACTIVE', [_invoice('PAID')]), contains('Tất toán'));
    });

    test('còn công nợ thì phải thu hết', () {
      expect(ContractRules.cancelBlockReason('ACTIVE', [_invoice('PENDING', remaining: 10)]), contains('công nợ'));
    });

    test('hóa đơn đã hủy không chặn', () {
      expect(ContractRules.cancelBlockReason('ACTIVE', [_invoice('VOID', paid: 5, remaining: 5)]), isNull);
      expect(ContractRules.cancelBlockReason('DRAFT', const []), isNull);
    });
  });

  group('tên phòng và tiền cọc mặc định', () {
    test('thêm tiền tố P. khi số phòng chưa có chữ P', () {
      expect(ContractService.roomLabel('101'), 'Phòng P.101');
      expect(ContractService.roomLabel('P101'), 'Phòng P101');
      expect(ContractService.roomLabel('p2'), 'Phòng p2');
      expect(ContractService.roomLabel('  '), 'Phòng của bạn');
      expect(ContractService.roomLabel(null), 'Phòng của bạn');
    });

    test('tiền cọc theo tỷ lệ, mặc định bằng một tháng', () {
      expect(ContractService.defaultDeposit(3000000, null), 3000000);
      expect(ContractService.defaultDeposit(3000000, 50), 1500000);
      expect(ContractService.defaultDeposit(1000001, 50), 500001);
    });
  });
}
