import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/invoice_service.dart';
import 'package:room_rental_mobile/core/services/motel_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/invoice_adjust_sheet.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/invoice_delete_dialog.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/invoice_generate_sheet.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/invoice_widgets.dart';
import 'package:room_rental_mobile/presentation/screens/manager/invoices/manual_payment_sheet.dart';
import 'package:room_rental_mobile/presentation/widgets/invoice_detail_sheet.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

Map<String, dynamic> invoiceJson({
  int id = 12,
  String status = 'PENDING',
  double total = 2000000,
  double paid = 0,
  String? cancelReason,
}) =>
    {
      'id': id,
      'roomId': 1,
      'roomNumber': '101',
      'billingMonth': '2026-06-01',
      'dueDate': '2026-06-10',
      'totalAmount': total,
      'paidAmount': paid,
      'status': status,
      if (cancelReason != null) 'cancelReason': cancelReason,
      'details': [
        {'id': 1, 'serviceId': 1, 'serviceName': 'Tiền phòng', 'totalCost': total},
      ],
    };

InvoiceResult invoice({String status = 'PENDING', double total = 2000000, double paid = 0}) =>
    InvoiceResult.fromJson(invoiceJson(status: status, total: total, paid: paid));

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  /// Dựng một nút, bấm vào thì mở hộp thoại hoặc khung cần thử.
  Future<void> openSheet(WidgetTester tester, void Function(BuildContext) open) async {
    useTallScreen(tester);
    await server.run(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) => TextButton(onPressed: () => open(context), child: const Text('Mở'))),
        ),
      ));
      await tester.tap(find.text('Mở'));
      await settle(tester);
    });
  }

  group('Ghi nhận đã thu', () {
    const path = '/api/v1/payments/manual';

    testWidgets('điền sẵn số còn lại', (tester) async {
      await openSheet(tester, (c) => showManualPaymentSheet(c, invoice(total: 900000, paid: 400000, status: 'PARTIAL')));
      expect(find.text('Xác nhận đã thu 500.000đ'), findsOneWidget);
    });

    testWidgets('số tiền bằng 0 thì không gửi', (tester) async {
      await openSheet(tester, (c) => showManualPaymentSheet(c, invoice()));
      await tester.enterText(find.byType(TextField).first, '0');
      await tester.pump();
      await tapAndSettle(tester, server, find.textContaining('Xác nhận đã thu'));
      expect(find.text('Số tiền phải lớn hơn 0.'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('chọn chuyển khoản thì gửi đúng phương thức và số tiền', (tester) async {
      server.on('POST', path, {'id': 1});
      await openSheet(tester, (c) => showManualPaymentSheet(c, invoice(total: 750000)));
      await tapAndSettle(tester, server, find.text('Chuyển khoản'));
      await tapAndSettle(tester, server, find.textContaining('Xác nhận đã thu'));
      expect(server.lastBody['paymentMethod'], 'BANK_TRANSFER');
      expect(server.lastBody['amount'], 750000);
    });
  });

  group('Xóa hóa đơn', () {
    testWidgets('chưa nhập lý do thì nút xóa bị khóa', (tester) async {
      await openSheet(tester, (c) => showDeleteInvoiceDialog(c, invoice()));
      final button = find.ancestor(of: find.text('Xóa hóa đơn'), matching: find.byType(ElevatedButton));
      final anyButton = button.evaluate().isNotEmpty
          ? button
          : find.ancestor(of: find.text('Xóa hóa đơn'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      expect(tester.widget<ButtonStyleButton>(anyButton).onPressed, isNull);
    });

    testWidgets('nhập lý do rồi xóa thì gửi lý do lên server', (tester) async {
      server.on('DELETE', '/api/v1/invoices/12', null);
      await openSheet(tester, (c) => showDeleteInvoiceDialog(c, invoice()));
      await tester.enterText(find.byType(TextField), 'Lập nhầm phòng');
      await tester.pump();
      await tapAndSettle(tester, server, find.text('Xóa hóa đơn'));
      expect(server.lastQuery['reason'], 'Lập nhầm phòng');
      expect(find.text('Giữ lại'), findsNothing);
    });

    testWidgets('Giữ lại thì không gửi gì', (tester) async {
      await openSheet(tester, (c) => showDeleteInvoiceDialog(c, invoice()));
      await tapAndSettle(tester, server, find.text('Giữ lại'));
      expect(server.requests, isEmpty);
    });
  });

  group('Tạo hóa đơn tháng', () {
    testWidgets('chưa có khu trọ thì khóa nút tạo', (tester) async {
      await openSheet(tester, (c) => showInvoiceGenerateSheet(c, motels: const []));
      expect(find.textContaining('Chưa có khu trọ nào.'), findsOneWidget);
    });

    testWidgets('chọn sẵn một khu rồi tạo, phòng thiếu chỉ số được liệt kê', (tester) async {
      server.on('POST', '/api/v1/invoices/generate', {
        'invoices': [invoiceJson()],
        'skippedRooms': [
          {'roomId': 2, 'roomNumber': '102', 'reason': 'Thiếu chỉ số APPROVED'},
          {'roomId': 3, 'roomNumber': '103', 'reason': 'Đã có hóa đơn kỳ này'},
        ],
      });
      final motel = MotelResult.fromJson({'id': 1, 'name': 'Khu A', 'address': 'x'});
      await openSheet(tester, (c) => showInvoiceGenerateSheet(c, motels: [motel], initialMotelId: 1));
      await tapAndSettle(tester, server, find.text('Tạo hóa đơn'));
      expect(server.lastBody['motelId'], 1);
      expect(find.text('Bỏ qua 1 phòng chưa có chỉ số APPROVED'), findsOneWidget);
      expect(find.text('1 phòng đã có hóa đơn kỳ này (không tạo trùng)'), findsOneWidget);
    });
  });

  group('Hủy và tái cấp', () {
    testWidgets('chưa sửa gì thì không cho tái cấp', (tester) async {
      await openSheet(tester, (c) => showInvoiceAdjustSheet(c, invoice()));
      expect(find.text('Chưa có khoản phụ thu hay giảm trừ.'), findsOneWidget);
      await tapAndSettle(tester, server, find.text('Xác nhận tái cấp'));
      expect(server.requests, isEmpty);
    });

    testWidgets('thêm khoản thì có lựa chọn phụ thu hoặc giảm trừ và bỏ được', (tester) async {
      await openSheet(tester, (c) => showInvoiceAdjustSheet(c, invoice()));
      await tapAndSettle(tester, server, find.text('Thêm khoản'));
      expect(find.text('Phụ thu'), findsOneWidget);
      expect(find.text('Giảm trừ'), findsOneWidget);
      await tapAndSettle(tester, server, find.byTooltip('Bỏ khoản này'));
      expect(find.text('Chưa có khoản phụ thu hay giảm trừ.'), findsOneWidget);
    });
  });

  group('Chi tiết hóa đơn', () {
    const path = '/api/v1/invoices/12';
    const transactions = '/api/v1/payments/transactions';

    setUp(() => server.on('GET', transactions, pageOf([])));

    testWidgets('lỗi tải thì có nút Thử lại', (tester) async {
      server.fail('GET', path, 500);
      await openSheet(tester, (c) => InvoiceDetailSheet.show(c, invoiceId: 12));
      expect(find.text('Thử lại'), findsOneWidget);
    });

    testWidgets('hóa đơn đã trả đủ thì không còn mục thanh toán VietQR', (tester) async {
      server.on('GET', path, invoiceJson(status: 'PAID', paid: 2000000));
      await openSheet(tester, (c) => InvoiceDetailSheet.show(c, invoiceId: 12, isManager: true));
      expect(find.text('Hóa đơn #12'), findsOneWidget);
      expect(find.textContaining('Không thể hủy hoặc xóa'), findsOneWidget);
      expect(find.text('Thanh toán VietQR'), findsNothing);
    });

    testWidgets('hóa đơn đã hủy hiện lý do và không có thao tác', (tester) async {
      server.on('GET', path, invoiceJson(status: 'VOID', cancelReason: 'Ghi sai số'));
      await openSheet(tester, (c) => InvoiceDetailSheet.show(c, invoiceId: 12, isManager: true));
      expect(find.text('Lý do hủy: Ghi sai số'), findsOneWidget);
      expect(find.text('Ghi nhận đã thu'), findsNothing);
      expect(find.text('Hủy & tái cấp'), findsNothing);
    });

    testWidgets('sao chép tóm tắt đưa nội dung vào bộ nhớ tạm', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      server.on('GET', path, invoiceJson(status: 'PAID', paid: 2000000));
      await openSheet(tester, (c) => InvoiceDetailSheet.show(c, invoiceId: 12));
      await tapAndSettle(tester, server, find.text('Sao chép tóm tắt'));
      expect(copied, contains('HÓA ĐƠN #12 - Phòng 101'));
      expect(copied, contains('Tổng cộng: 2.000.000đ'));
      expect(copied, contains('Còn lại: 0đ'));
    });
  });

  group('Thành phần hóa đơn', () {
    Future<void> show(WidgetTester tester, Widget child) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

    testWidgets('nhãn trạng thái hiện tiếng Việt', (tester) async {
      await show(tester, const InvoiceStatusBadge('PARTIAL'));
      expect(find.textContaining('một phần'), findsOneWidget);
    });

    testWidgets('chip lọc bấm được', (tester) async {
      var taps = 0;
      await show(tester, InvoiceFilterChip(label: 'Chờ thu', selected: false, onTap: () => taps++));
      await tester.tap(find.text('Chờ thu'));
      expect(taps, 1);
    });

    test('cleanError dùng câu cho người dùng', () {
      expect(cleanError(Exception('Sai mã')), 'Sai mã');
    });
  });
}
