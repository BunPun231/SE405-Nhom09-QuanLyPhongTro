import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/models/invoice_breakdown.dart';
import 'package:room_rental_mobile/core/services/invoice_service.dart';

import '../support/fake_server.dart';

InvoiceResult invoice({
  int id = 1,
  int roomId = 10,
  String? roomNumber = '101',
  String month = '2026-03-01',
  double total = 1000000,
  double paid = 0,
  double deduction = 0,
  String status = 'PENDING',
  String type = 'MONTHLY',
  Object? snapshot,
  List<Map<String, dynamic>> details = const [],
}) =>
    InvoiceResult.fromJson({
      'id': id,
      'roomId': roomId,
      'roomNumber': roomNumber,
      'billingMonth': month,
      'totalAmount': total,
      'paidAmount': paid,
      'balanceDeduction': deduction,
      'status': status,
      'invoiceType': type,
      if (snapshot != null) 'calculationSnapshot': snapshot,
      'details': details,
    });

Map<String, dynamic> snap(List<Map<String, dynamic>> items, [Map<String, dynamic> extra = const {}]) =>
    {'items': items, ...extra};

void main() {
  group('formatVnd và parseVndInput', () {
    test('nhóm hàng nghìn bằng dấu chấm và giữ dấu âm', () {
      expect(formatVnd(0), '0đ');
      expect(formatVnd(999), '999đ');
      expect(formatVnd(1500000), '1.500.000đ');
      expect(formatVnd(-25000), '-25.000đ');
    });

    test('làm tròn số lẻ và bỏ được ký hiệu tiền', () {
      expect(formatVnd(1999.6), '2.000đ');
      expect(formatVnd(1234, withSymbol: false), '1.234');
    });

    test('đọc lại chuỗi đã định dạng, chuỗi rỗng hoặc chỉ có dấu trừ trả null', () {
      expect(parseVndInput('1.500.000đ'), 1500000);
      expect(parseVndInput('-20.000'), -20000);
      expect(parseVndInput(''), isNull);
      expect(parseVndInput('-'), isNull);
      expect(parseVndInput('abc'), isNull);
    });
  });

  group('Định dạng ngày tháng', () {
    test('tháng tính tiền nhận cả yyyy-MM lẫn ngày đầy đủ', () {
      expect(formatBillingMonth('2026-03'), 'Tháng 3/2026');
      expect(formatBillingMonth('2026-11-01'), 'Tháng 11/2026');
      expect(formatBillingMonth(null), '-');
      expect(formatBillingMonth('không rõ'), 'không rõ');
    });

    test('ngày kiểu Việt Nam, thêm giờ khi được yêu cầu', () {
      expect(formatDateVi('2026-01-05'), '05/01/2026');
      expect(formatDateVi('2026-01-05T08:07:00', withTime: true), '08:07 05/01/2026');
      expect(formatDateVi(''), '-');
      expect(formatDateVi('xyz'), 'xyz');
    });

    test('billingMonthKey luôn đủ hai chữ số tháng', () {
      expect(billingMonthKey(DateTime(2026, 4, 30)), '2026-04');
      expect(billingMonthKey(DateTime(2026, 12)), '2026-12');
    });

    test('nhãn trạng thái hóa đơn, trạng thái lạ giữ nguyên', () {
      expect(invoiceStatusLabel('PENDING'), 'Chờ thanh toán');
      expect(invoiceStatusLabel('PARTIAL'), 'Thanh toán một phần');
      expect(invoiceStatusLabel('PAID'), 'Đã thanh toán');
      expect(invoiceStatusLabel('VOID'), 'Đã hủy');
      expect(invoiceStatusLabel('CANCELLED'), 'Đã hủy');
      expect(invoiceStatusLabel('LẠ'), 'LẠ');
    });
  });

  group('InvoiceDetail.fromJson', () {
    test('tự suy ra loại phí từ tên khi server không gửi chargeType', () {
      expect(InvoiceDetail.fromJson({'serviceName': 'Tiền điện'}).chargeType, 'PER_INDEX');
      expect(InvoiceDetail.fromJson({'serviceName': 'Nước sinh hoạt'}).chargeType, 'PER_INDEX');
      expect(InvoiceDetail.fromJson({'serviceName': 'Internet'}).chargeType, 'FIXED');
      expect(InvoiceDetail.fromJson({'serviceName': 'Phụ thu vệ sinh'}).chargeType, 'ADJUSTMENT');
    });

    test('nhận tên trường thay thế và số dạng chuỗi', () {
      final d = InvoiceDetail.fromJson(
          {'id': '7', 'description': 'Gửi xe', 'lineTotal': '120000', 'quantity': '2', 'basePrice': 60000});
      expect(d.id, 7);
      expect(d.serviceName, 'Gửi xe');
      expect(d.totalCost, 120000);
      expect(d.consumption, 2);
      expect(d.unitPrice, 60000);
    });

    test('dòng giảm trừ được coi là điều chỉnh dù chargeType khác', () {
      final d = InvoiceDetail.fromJson({'serviceName': 'Giảm trừ tiền phòng', 'chargeType': 'FIXED'});
      expect(d.isAdjustment, isTrue);
    });
  });

  group('Trạng thái và số tiền của InvoiceResult', () {
    test('số còn lại tự tính khi server không gửi và không bao giờ âm', () {
      expect(invoice(total: 500, paid: 100, deduction: 50).remainingAmount, 350);
      expect(invoice(total: 500, paid: 900).remainingAmount, 0);
    });

    test('chỉ hóa đơn chờ và chưa trả đồng nào mới sửa hoặc xóa được', () {
      expect(invoice().canAdjust, isTrue);
      expect(invoice().canDelete, isTrue);
      expect(invoice(paid: 1).canAdjust, isFalse);
      expect(invoice(status: 'PARTIAL', paid: 1).canDelete, isFalse);
      expect(invoice(status: 'PAID').canAdjust, isFalse);
    });

    test('hóa đơn đã trả hiện tổng tiền, chưa trả hiện số còn nợ', () {
      expect(invoice(total: 800, paid: 300, status: 'PARTIAL').displayAmount, 500);
      expect(invoice(total: 800, paid: 800, status: 'PAID').displayAmount, 800);
      expect(invoice(total: 800, paid: 800, status: 'PAID').debt, 0);
    });

    test('tỷ lệ đã trả tính trên phần phải trả sau khấu trừ', () {
      expect(invoice(total: 1000, deduction: 200, paid: 400).paidRatio, 0.5);
      expect(invoice(total: 1000, deduction: 1000).paidRatio, 1);
      expect(invoice(total: 1000, paid: 5000).paidRatio, 1);
    });

    test('tên phòng dùng id khi không có số phòng', () {
      expect(invoice().roomLabel, 'Phòng 101');
      expect(invoice(roomNumber: null).roomLabel, 'Phòng #10');
      expect(invoice(roomNumber: '').roomLabel, 'Phòng #10');
    });

    test('nhãn khấu trừ đổi theo hóa đơn tất toán', () {
      expect(invoice(type: 'SETTLEMENT').deductionLabel, 'Khấu trừ tiền cọc');
      expect(invoice().deductionLabel, 'Khấu trừ số dư / tiền cọc');
    });

    test('snapshot hỏng hoặc không phải object thì bỏ qua', () {
      expect(invoice(snapshot: '{hỏng').snapshot, isNull);
      expect(invoice(snapshot: '[1,2]').snapshot, isNull);
      expect(invoice(snapshot: '').snapshot, isNull);
    });

    test('snapshot gửi dạng object vẫn đọc được hóa đơn bị thay thế', () {
      final inv = invoice(snapshot: {'replacesInvoiceId': 42});
      expect(inv.replacesInvoiceId, 42);
      expect(invoice().replacesInvoiceId, isNull);
    });
  });

  group('buildInvoiceLines', () {
    test('lấy chỉ số cũ mới từ snapshot khi dòng chi tiết không có', () {
      final lines = buildInvoiceLines(invoice(
        snapshot: snap([
          {'serviceId': 3, 'chargeType': 'PER_INDEX', 'oldReading': 100, 'newReading': 150},
        ]),
        details: [
          {'id': 1, 'serviceId': 3, 'serviceName': 'Điện', 'consumption': 50, 'unitPrice': 3500, 'totalCost': 175000},
        ],
      ));
      expect(lines.single.oldReading, 100);
      expect(lines.single.newReading, 150);
      expect(lines.single.isMeter, isTrue);
      expect(lines.single.consumption, 50);
      expect(lines.single.meterUnit, 'số');
    });

    test('dịch vụ cố định không kế thừa chỉ số từ snapshot', () {
      final lines = buildInvoiceLines(invoice(
        snapshot: snap([
          {'serviceId': 4, 'chargeType': 'FIXED', 'oldReading': 1, 'newReading': 9},
        ]),
        details: [
          {'id': 2, 'serviceId': 4, 'serviceName': 'Internet', 'totalCost': 100000},
        ],
      ));
      expect(lines.single.isMeter, isFalse);
      expect(lines.single.consumption, isNull);
    });

    test('không có dòng chi tiết thì dựng từ snapshot, giá nhân số lượng', () {
      final lines = buildInvoiceLines(invoice(
        snapshot: snap([
          {'serviceId': 1, 'serviceName': 'Tiền phòng', 'chargeType': 'FIXED', 'basePrice': 2000000, 'quantity': 3},
          {'serviceId': 2, 'serviceName': 'Nước', 'chargeType': 'METERED', 'basePrice': 15000, 'quantity': 4,
            'oldReading': 10, 'newReading': 14},
        ]),
      ));
      expect(lines[0].amount, 2000000);
      expect(lines[1].amount, 60000);
      expect(lines[1].meterUnit, 'khối');
    });

    test('chỉ số mới nhỏ hơn cũ thì tiêu thụ tính bằng 0', () {
      final lines = buildInvoiceLines(invoice(
        snapshot: snap([
          {'serviceId': 2, 'chargeType': 'PER_INDEX', 'oldReading': 20, 'newReading': 5},
        ]),
      ));
      expect(lines.single.consumption, 0);
      expect(lines.single.name, 'Khoản phí');
    });
  });

  group('InvoiceTotals và filterInvoices', () {
    final list = [
      invoice(id: 12, roomNumber: 'A101', month: '2026-03-01', total: 100, paid: 40, status: 'PARTIAL'),
      invoice(id: 25, roomId: 20, roomNumber: 'B202', month: '2026-04-01', total: 200, status: 'PENDING'),
      invoice(id: 31, roomNumber: 'A101', month: '2026-04-01', total: 900, status: 'VOID'),
    ];

    test('tổng bỏ qua hóa đơn đã hủy', () {
      final t = InvoiceTotals.of(list);
      expect(t.count, 2);
      expect(t.total, 300);
      expect(t.paid, 40);
      expect(t.remaining, 260);
    });

    test('lọc theo trạng thái, tháng và phòng', () {
      expect(filterInvoices(list, status: 'PENDING').map((i) => i.id), [25]);
      expect(filterInvoices(list, billingMonth: '2026-04').map((i) => i.id), [25, 31]);
      expect(filterInvoices(list, roomId: 20).map((i) => i.id), [25]);
    });

    test('từ khóa toàn số chỉ so với mã hóa đơn và số phòng, không so với năm', () {
      expect(filterInvoices(list, query: '#12').map((i) => i.id), [12]);
      expect(filterInvoices(list, query: '202').map((i) => i.id), [25]);
      expect(filterInvoices(list, query: '2026'), isEmpty);
    });

    test('từ khóa chữ tìm được theo số phòng và nhãn tháng, không phân biệt hoa thường', () {
      expect(filterInvoices(list, query: '  b202 ').map((i) => i.id), [25]);
      expect(filterInvoices(list, query: 'tháng 3').map((i) => i.id), [12]);
      expect(filterInvoices(list, query: ''), hasLength(3));
    });
  });

  group('Kết quả tạo hóa đơn hàng loạt', () {
    final result = InvoiceGenerationResult.fromJson({
      'invoices': [
        {'id': 1, 'totalAmount': 100},
        {'id': 2, 'totalAmount': 250},
      ],
      'skippedRooms': [
        {'roomId': 1, 'roomNumber': '101', 'reason': 'Đã có hóa đơn tháng này'},
        {'roomId': 2, 'reason': 'Thiếu chỉ số điện'},
        {'roomId': 3, 'reason': 'Lỗi không xác định'},
      ],
    });

    test('phân loại phòng bị bỏ qua theo lý do', () {
      expect(result.alreadyInvoicedRooms.single.roomId, 1);
      expect(result.missingReadingRooms.single.roomId, 2);
      expect(result.errorRooms.single.roomId, 3);
      expect(result.errorRooms.single.roomLabel, 'Phòng #3');
    });

    test('đếm và cộng tiền các hóa đơn vừa tạo', () {
      expect(result.createdCount, 2);
      expect(result.createdTotal, 350);
    });

    test('dữ liệu rỗng cho kết quả rỗng', () {
      final empty = InvoiceGenerationResult.fromJson(null);
      expect(empty.createdCount, 0);
      expect(empty.skippedRooms, isEmpty);
    });
  });

  group('InvoiceAdjustmentCalculator', () {
    InvoiceLine meter({int detailId = 1, double amount = 175000, double price = 3500}) => InvoiceLine(
          detailId: detailId,
          serviceId: 3,
          name: 'Điện',
          chargeType: 'PER_INDEX',
          quantity: 50,
          unitPrice: price,
          amount: amount,
          oldReading: 100,
          newReading: 150,
          isAdjustment: false,
        );
    const rent = InvoiceLine(
      detailId: 9,
      serviceId: 1,
      name: 'Tiền phòng',
      chargeType: 'FIXED',
      quantity: 1,
      unitPrice: 2000000,
      amount: 2000000,
      oldReading: null,
      newReading: null,
      isAdjustment: false,
    );

    test('sửa chỉ số tính lại theo đơn giá', () {
      final c = InvoiceAdjustmentCalculator(
        lines: [rent, meter()],
        correctedReadings: {3: 130},
        editedAmounts: const {},
        adjustments: const [],
      );
      expect(c.newTotal, 2105000);
      expect(c.difference, -70000);
      expect(c.isApproximate, isFalse);
      expect(c.hasChanges, isTrue);
    });

    test('nhiều bậc thì ước lượng theo giá trung bình và đánh dấu xấp xỉ', () {
      final c = InvoiceAdjustmentCalculator(
        lines: [meter(detailId: 1, amount: 100000), meter(detailId: 2, amount: 100000)],
        correctedReadings: {3: 125},
        editedAmounts: const {},
        adjustments: const [],
      );
      expect(c.newTotal, 100000);
      expect(c.isApproximate, isTrue);
    });

    test('sửa số tiền một dòng và cộng thêm phụ thu', () {
      final c = InvoiceAdjustmentCalculator(
        lines: const [rent],
        correctedReadings: const {},
        editedAmounts: {9: 1800000},
        adjustments: [InvoiceAdjustmentItem(description: 'Vệ sinh', amount: 50000)],
      );
      expect(c.originalTotal, 2000000);
      expect(c.newTotal, 1850000);
    });

    test('nhập lại đúng số cũ thì không tính là thay đổi', () {
      final c = InvoiceAdjustmentCalculator(
        lines: const [rent],
        correctedReadings: const {},
        editedAmounts: {9: 2000000},
        adjustments: [InvoiceAdjustmentItem(description: '', amount: 0)],
      );
      expect(c.hasChanges, isFalse);
    });

    test('kiểm tra lý do, mô tả, chỉ số lùi và tổng âm', () {
      InvoiceAdjustmentCalculator calc({
        Map<int, double> readings = const {},
        List<InvoiceAdjustmentItem> adj = const [],
      }) =>
          InvoiceAdjustmentCalculator(
              lines: [meter()], correctedReadings: readings, editedAmounts: const {}, adjustments: adj);

      expect(calc().validate('  '), contains('lý do'));
      expect(calc(adj: [InvoiceAdjustmentItem(description: ' ', amount: 1)]).validate('Sai'), contains('mô tả'));
      expect(calc(readings: {3: 90}).validate('Sai'), contains('chỉ số cũ (100)'));
      expect(
        calc(adj: [InvoiceAdjustmentItem(description: 'Bớt', amount: -900000)]).validate('Sai'),
        contains('không được âm'),
      );
      expect(calc(readings: {3: 160}).validate('Sai'), isNull);
    });

    test('khoản điều chỉnh làm tròn tiền và cắt khoảng trắng khi gửi đi', () {
      final item = InvoiceAdjustmentItem(description: ' Phụ thu ', amount: 999.7);
      expect(item.isSurcharge, isTrue);
      expect(item.toJson(), {'description': 'Phụ thu', 'amount': 1000});
      expect(InvoiceAdjustmentItem(description: 'x', amount: -1).isSurcharge, isFalse);
    });
  });

  group('InvoiceBreakdown', () {
    test('điện lũy tiến: cộng từng bậc và viết rõ công thức', () {
      final b = InvoiceBreakdown.of(invoice(
        snapshot: snap([
          {
            'serviceId': 3,
            'serviceName': 'Điện',
            'chargeType': 'PER_INDEX',
            'oldReading': 100,
            'newReading': 220,
            'pricingTiers': [
              {'tierStart': 100, 'tierEnd': null, 'pricePerUnit': 3000},
              {'tierStart': 0, 'tierEnd': 100, 'pricePerUnit': 2000},
            ],
          },
        ]),
      ));
      expect(b.lines.single.amount, 260000);
      expect(b.lines.single.unitPrice, isNull);
      final steps = b.formulas.single.steps;
      expect(steps.first, 'Tiêu thụ: 220 - 100 = 120 số');
      expect(steps, contains('Bậc 1 (0 → 100): 100 × 2.000đ = 200.000đ'));
      expect(steps, contains('Bậc 2 (100 → trở lên): 20 × 3.000đ = 60.000đ'));
      expect(steps.last, 'Cộng: 260.000đ');
    });

    test('phí theo người và theo số lượng', () {
      final b = InvoiceBreakdown.of(invoice(
        snapshot: snap([
          {'serviceName': 'Rác', 'chargeType': 'PER_PERSON', 'basePrice': 20000, 'activeResidents': 3},
          {'serviceName': 'Gửi xe', 'chargeType': 'PER_QUANTITY', 'basePrice': 100000, 'quantity': 2},
        ]),
      ));
      expect(b.lines[0].amount, 60000);
      expect(b.lines[0].usage, 'Số người: 3');
      expect(b.lines[0].unitPrice, 'Đơn giá: 20.000đ/người');
      expect(b.lines[1].amount, 200000);
      expect(b.formulas[1].steps.single, '100.000đ × 2 = 200.000đ');
    });

    test('nước có số lẻ hiển thị dấu phẩy', () {
      final b = InvoiceBreakdown.of(invoice(
        snapshot: snap([
          {'serviceName': 'Nước', 'chargeType': 'PER_INDEX', 'basePrice': 10000, 'oldReading': 1, 'newReading': 3.5},
        ]),
      ));
      expect(b.lines.single.usage, 'Chỉ số: 1 → 3,50 (dùng 2,50 khối)');
    });

    test('hóa đơn tất toán thêm dòng chênh lệch theo ngày ở và gọi dòng lạ là đền bù', () {
      final b = InvoiceBreakdown.of(invoice(
        type: 'SETTLEMENT',
        total: 700000,
        details: [
          {'id': 1, 'serviceName': 'Vỡ kính', 'totalCost': 200000},
          {'id': 2, 'serviceName': 'Tiền phòng tháng 3', 'totalCost': 900000},
        ],
      ));
      expect(b.lines[0].typeLabel, 'Đền bù hư hại');
      expect(b.lines[1].typeLabel, 'Tiền phòng');
      expect(b.lines.last.name, 'Điều chỉnh theo số ngày ở');
      expect(b.lines.last.amount, -400000);
    });

    test('dòng không khớp snapshot có số lượng thì hiện đơn giá', () {
      final b = InvoiceBreakdown.of(invoice(
        details: [
          {'id': 1, 'serviceName': 'Chìa khóa', 'quantity': 2, 'unitPrice': 30000},
        ],
      ));
      expect(b.lines.single.amount, 60000);
      expect(b.lines.single.usage, 'Số lượng: 2');
      expect(b.lines.single.unitPrice, 'Đơn giá: 30.000đ');
      expect(b.formulas, isEmpty);
    });
  });

  group('InvoiceService', () {
    useSignedInSession();
    late FakeServer server;
    setUp(() => server = FakeServer());

    const page = {'content': [], 'page': 0, 'size': 20, 'totalElements': 0, 'totalPages': 0};

    test('generate thêm ngày mùng 1 cho tháng yyyy-MM', () async {
      server.on('POST', '/api/v1/invoices/generate', {'invoices': [], 'skippedRooms': []});
      await server.run(() => InvoiceService.generate(motelId: 5, billingMonth: '2026-03'));
      expect(server.lastBody, {'motelId': 5, 'billingMonth': '2026-03-01'});
    });

    test('list chỉ gửi bộ lọc được chọn', () async {
      server.on('GET', '/api/v1/invoices', page);
      await server.run(() => InvoiceService.list(motelId: 2, status: '', billingMonth: '2026-03-01'));
      expect(server.lastQuery, {'motelId': '2', 'billingMonth': '2026-03-01', 'page': '0', 'size': '50'});
    });

    test('listMine gọi đường dẫn của khách thuê', () async {
      server.on('GET', '/api/v1/invoices/me', page);
      await server.run(() => InvoiceService.listMine(status: 'PAID', page: 2));
      expect(server.lastQuery, {'status': 'PAID', 'page': '2', 'size': '20'});
    });

    test('get và getPaymentInfo đọc đúng dữ liệu', () async {
      server.on('GET', '/api/v1/invoices/8', {'id': 8, 'status': 'PAID'});
      server.on('GET', '/api/v1/invoices/8/payment-info',
          {'bankId': 'VCB', 'bankAccount': '123', 'amount': 5000, 'memo': 'HD8'});
      final inv = await server.run(() => InvoiceService.get(8, fresh: true));
      final info = await server.run(() => InvoiceService.getPaymentInfo(8));
      expect(inv.status, 'PAID');
      expect(info.bankId, 'VCB');
      expect(info.amount, 5000);
      expect(info.qrUrl, '');
    });

    test('adjust gửi khóa dạng chuỗi, làm tròn tiền và bỏ khoản bằng 0', () async {
      server.on('POST', '/api/v1/invoices/4/adjust', {'id': 5});
      await server.run(() => InvoiceService.adjust(4,
          reason: ' Ghi sai ',
          correctedReadings: {3: 130.0},
          editedAmounts: {9: 100.6},
          adjustments: [
            InvoiceAdjustmentItem(description: 'A', amount: 0),
            InvoiceAdjustmentItem(description: 'B', amount: -10),
          ]));
      expect(server.lastBody, {
        'reason': 'Ghi sai',
        'correctedReadings': {'3': 130.0},
        'customAdjustments': {'9': 101},
        'adjustments': [
          {'description': 'B', 'amount': -10}
        ],
      });
    });

    test('delete mã hóa lý do trên đường dẫn', () async {
      server.on('DELETE', '/api/v1/invoices/4', null);
      await server.run(() => InvoiceService.delete(4, reason: ' Tạo nhầm & trùng '));
      expect(server.lastQuery['reason'], 'Tạo nhầm & trùng');
      await server.run(() => InvoiceService.delete(4, reason: '  '));
      expect(server.lastQuery, isEmpty);
    });

    test('các API số dư', () async {
      server.on('GET', '/api/v1/invoices/my-balance', 1500);
      server.on('GET', '/api/v1/invoices/balance/u9', 20);
      server.on('GET', '/api/v1/invoices/balances', {'a': 1, 'b': 2.5});
      expect(await server.run(InvoiceService.getMyBalance), 1500.0);
      expect(await server.run(() => InvoiceService.getResidentBalance('u9')), 20.0);
      expect(await server.run(() => InvoiceService.getResidentBalances(['a', 'b'])), {'a': 1.0, 'b': 2.5});
      expect(server.lastQuery['residentIds'], 'a,b');
    });

    test('danh sách cư dân rỗng thì không gọi server', () async {
      expect(await server.run(() => InvoiceService.getResidentBalances(const [])), isEmpty);
      expect(server.requests, isEmpty);
    });

    test('server từ chối thì ném lỗi kèm mã trạng thái', () async {
      server.fail('POST', '/api/v1/invoices/generate', 403);
      await expectLater(
        server.run(() => InvoiceService.generate(motelId: 1, billingMonth: '2026-01-01')),
        apiError(403),
      );
      expect(jsonDecode(jsonEncode(server.lastBody))['billingMonth'], '2026-01-01');
    });
  });
}
