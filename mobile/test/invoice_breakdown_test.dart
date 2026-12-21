import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/models/invoice_breakdown.dart';
import 'package:room_rental_mobile/core/services/invoice_service.dart';

Map<String, dynamic> _detail(String description, num quantity, num unitPrice, {int? serviceId}) => {
      'id': 1,
      'description': description,
      'quantity': quantity,
      'unitPrice': unitPrice,
      'lineTotal': quantity * unitPrice,
      'serviceId': serviceId,
    };

InvoiceResult _invoice({
  required num total,
  num paid = 0,
  num deduction = 0,
  num? remaining,
  String status = 'PENDING',
  String type = 'MONTHLY',
  List<Map<String, dynamic>> details = const [],
  List<Map<String, dynamic>>? items,
}) =>
    InvoiceResult.fromJson({
      'id': 7,
      'contractId': 1,
      'roomId': 10,
      'billingMonth': '2026-06-01',
      'totalAmount': total,
      'paidAmount': paid,
      'balanceDeduction': deduction,
      'remainingAmount': remaining,
      'status': status,
      'invoiceType': type,
      'details': details,
      'calculationSnapshot': items == null ? null : jsonEncode({'items': items}),
    });

void main() {
  group('số tiền còn phải đóng', () {
    test('hóa đơn tất toán trừ tiền cọc, không chỉ trừ phần đã thu', () {
      final inv = _invoice(total: 1600000, deduction: 1000000, remaining: 600000, type: 'SETTLEMENT');

      expect(inv.isSettlement, isTrue);
      expect(inv.remainingAmount, 600000);
      expect(inv.displayAmount, 600000);
      expect(inv.debt, 600000);
    });

    test('tự tính khi backend không trả remainingAmount', () {
      expect(_invoice(total: 1600000, paid: 100000, deduction: 1000000).remainingAmount, 500000);
    });

    test('hóa đơn đã thu hoặc đã hủy không còn nợ và hiện tổng tiền', () {
      expect(_invoice(total: 900000, deduction: 900000, remaining: 0, status: 'PAID').displayAmount, 900000);
      final voided = _invoice(total: 900000, remaining: 900000, status: 'VOID');
      expect(voided.debt, 0);
      expect(voided.displayAmount, 900000);
    });

    test('tiến độ tính trên số tiền khách thực phải đóng', () {
      expect(_invoice(total: 1600000, paid: 300000, deduction: 1000000, status: 'PARTIAL').paidRatio, 0.5);
    });
  });

  group('chi tiết khoản phí', () {
    test('hiện chỉ số, số người và đơn giá theo cách tính của dịch vụ', () {
      final lines = InvoiceBreakdown.of(_invoice(
        total: 3220000,
        details: [
          _detail('Tiền phòng', 1, 3000000),
          _detail('Điện (CS cũ: 100.00, CS mới: 120.00)', 20, 3500, serviceId: 5),
          _detail('Nước (3 người)', 3, 50000, serviceId: 6),
        ],
        items: [
          {'serviceId': null, 'serviceName': 'Tiền phòng', 'chargeType': 'FIXED', 'basePrice': 3000000},
          {'serviceId': 5, 'serviceName': 'Điện', 'chargeType': 'METERED', 'oldReading': 100, 'newReading': 120, 'basePrice': 3500, 'pricingTiers': []},
          {'serviceId': 6, 'serviceName': 'Nước', 'chargeType': 'PER_PERSON', 'activeResidents': 3, 'basePrice': 50000},
        ],
      )).lines;

      expect(lines.map((l) => l.amount), [3000000, 70000, 150000]);
      expect(lines[0].usage, isNull);
      expect(lines[1].name, 'Điện');
      expect(lines[1].usage, 'Chỉ số: 100 → 120 (dùng 20 số)');
      expect(lines[1].unitPrice, 'Đơn giá: 3.500đ/số');
      // Nước tính theo người, không phải theo đồng hồ dù tên có chữ "nước".
      expect(lines[2].typeLabel, 'Theo người');
      expect(lines[2].usage, 'Số người: 3');
    });

    test('giá bậc thang: mỗi dòng chỉ ghi lượng dùng của bậc đó và công thức đủ từng bậc', () {
      final result = InvoiceBreakdown.of(_invoice(
        total: 165000,
        details: [
          _detail('Điện (Bậc 1: 0 -> 50)', 50, 1500, serviceId: 5),
          _detail('Điện (Bậc 2: 50 -> trở lên)', 30, 3000, serviceId: 5),
        ],
        items: [
          {
            'serviceId': 5,
            'serviceName': 'Điện',
            'chargeType': 'PER_INDEX',
            'oldReading': 100,
            'newReading': 180,
            'basePrice': 0,
            'pricingTiers': [
              {'tierStart': 50, 'tierEnd': null, 'pricePerUnit': 3000},
              {'tierStart': 0, 'tierEnd': 50, 'pricePerUnit': 1500},
            ],
          },
        ],
      ));

      expect(result.lines.map((l) => l.usage), ['Tiêu thụ: 50 số', 'Tiêu thụ: 30 số']);
      expect(result.formulas.single.steps, [
        'Tiêu thụ: 180 - 100 = 80 số',
        'Bậc 1 (0 → 50): 50 × 1.500đ = 75.000đ',
        'Bậc 2 (50 → trở lên): 30 × 3.000đ = 90.000đ',
        'Cộng: 165.000đ',
      ]);
    });

    test('hóa đơn tất toán: phân biệt tiền phòng, dịch vụ, đền bù', () {
      final lines = InvoiceBreakdown.of(_invoice(
        total: 1700000,
        type: 'SETTLEMENT',
        details: [
          _detail('Hỏng khóa cửa', 1, 100000),
          _detail('Nước (2 người) (tính 15/30 ngày)', 1, 100000, serviceId: 6),
          _detail('Tiền phòng theo ngày', 1, 1500000),
        ],
      )).lines;

      expect(lines.map((l) => l.typeLabel), ['Đền bù hư hại', 'Dịch vụ', 'Tiền phòng']);
      expect(lines.map((l) => l.usage), everyElement(isNull));
    });

    test('hóa đơn tất toán cũ lưu dịch vụ nguyên giá vẫn cộng ra đúng tổng tiền', () {
      final lines = InvoiceBreakdown.of(_invoice(
        total: 1600000,
        type: 'SETTLEMENT',
        details: [
          _detail('Gửi xe', 2, 100000, serviceId: 8),
          _detail('Tiền phòng theo ngày', 1, 1500000),
        ],
      )).lines;

      expect(lines.last.name, 'Điều chỉnh theo số ngày ở');
      expect(lines.last.amount, -100000);
      expect(lines.fold<double>(0, (s, l) => s + l.amount), 1600000);
    });

    test('không có chi tiết thì dựng từ bản chụp cách tính', () {
      final lines = InvoiceBreakdown.of(_invoice(total: 70000, items: [
        {'serviceId': 5, 'serviceName': 'Điện', 'chargeType': 'METERED', 'oldReading': 100, 'newReading': 120, 'basePrice': 3500},
      ])).lines;

      expect(lines.single.amount, 70000);
      expect(lines.single.usage, 'Chỉ số: 100 → 120 (dùng 20 số)');
    });
  });
}
