import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/contract_create_wizard.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/settlement_wizard.dart';
import 'package:room_rental_mobile/presentation/screens/manager/manager_maintenance_screen.dart';
import 'package:room_rental_mobile/presentation/widgets/viet_qr_payment_sheet.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const motels = '/api/motels';
const khu = {'id': 1, 'name': 'Khu A', 'address': 'x'};

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(900, 3000);
    await server.run(() async {
      await tester.pumpWidget(MaterialApp(home: screen));
      await settle(tester);
    });
  }

  group('Lập hợp đồng', () {
    setUp(() {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', '$motels/1/rooms', pageOf([]));
      server.on('GET', '/api/residents', pageOf([
        {'userId': 'r1', 'fullName': 'Khách Cũ', 'phone': '0911222333'},
      ]));
    });

    testWidgets('chưa chọn khách thì không sang bước sau', (tester) async {
      await open(tester, const ContractCreateWizard());
      await tapAndSettle(tester, server, find.text('Tiếp tục'));
      expect(find.text('Vui lòng tìm và chọn khách thuê'), findsOneWidget);
    });

    testWidgets('khách mới: kiểm tra lần lượt tên, số điện thoại, CCCD', (tester) async {
      await open(tester, const ContractCreateWizard());
      await tapAndSettle(tester, server, find.text('Khách mới'));
      Future<void> next() => tapAndSettle(tester, server, find.text('Tiếp tục'));
      await next();
      expect(find.text('Vui lòng nhập họ tên khách thuê'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Người Mới');
      await tester.enterText(fields.at(1), '123');
      await next();
      expect(find.text('Số điện thoại phải gồm 10 chữ số, bắt đầu bằng 0'), findsOneWidget);
      await tester.enterText(fields.at(1), '0988777666');
      await tester.enterText(fields.at(2), '12');
      await next();
      expect(find.text('Số CCCD/CMND phải gồm 9 hoặc 12 chữ số'), findsOneWidget);
    });
  });

  group('Tất toán', () {
    final contract = ContractDetailResult.fromJson({
      'id': 7,
      'contractCode': 'HD-7',
      'roomId': 1,
      'motelId': 1,
      'startDate': '2026-01-01',
      'endDate': '2027-01-01',
      'status': 'ACTIVE',
      'depositStatus': 'PAID',
      'depositAmount': 3000000,
    });

    testWidgets('lấy chỉ số đã duyệt gần nhất làm mốc và chặn số nhỏ hơn', (tester) async {
      server.on('GET', '/api/v1/meter-readings', pageOf([
        {'id': 1, 'serviceName': 'Điện', 'billingMonth': '2026-05-01', 'newReading': 500, 'status': 'APPROVED'},
        {'id': 2, 'serviceName': 'Nước', 'billingMonth': '2026-05-01', 'newReading': 80, 'status': 'APPROVED'},
      ]));
      await open(tester, SettlementWizard(contract: contract));
      expect(find.text('Tất toán HĐ-7'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '400');
      await tester.enterText(fields.at(1), '90');
      await tapAndSettle(tester, server, find.text('Tiếp tục'));
      expect(find.textContaining('500'), findsWidgets);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });
  });

  group('Bảo trì của chủ trọ', () {
    const tickets = '/api/maintenance/motels/1/tickets';

    testWidgets('chưa có khu trọ', (tester) async {
      server.on('GET', motels, pageOf([]));
      await open(tester, const Scaffold(body: ManagerMaintenanceScreen()));
      expect(find.text('Chưa có khu trọ nào'), findsOneWidget);
    });

    testWidgets('chưa có yêu cầu nào', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', tickets, pageOf([]));
      await open(tester, const Scaffold(body: ManagerMaintenanceScreen()));
      expect(find.text('Chưa có yêu cầu bảo trì'), findsOneWidget);
    });

    testWidgets('giao việc khi chưa có thợ thì nhắc thêm thợ', (tester) async {
      server.on('GET', motels, pageOf([khu]));
      server.on('GET', tickets, pageOf([
        {'id': 3, 'roomNumber': '12', 'category': 'OTHER', 'status': 'OPEN', 'description': 'Hỏng khóa'},
      ]));
      server.on('GET', '/api/technicians', pageOf([]));
      await open(tester, const Scaffold(body: ManagerMaintenanceScreen()));
      expect(find.text('Hỏng khóa'), findsOneWidget);
      await tapAndSettle(tester, server, find.textContaining('Giao').first);
      expect(find.textContaining('Chưa có kỹ thuật viên nào'), findsOneWidget);
    });

    testWidgets('lỗi tải khu thì cho thử lại', (tester) async {
      server.fail('GET', motels, 500);
      await open(tester, const Scaffold(body: ManagerMaintenanceScreen()));
      expect(find.text('Thử lại'), findsOneWidget);
    });
  });

  group('Mã VietQR', () {
    const info = '/api/v1/invoices/5/payment-info';
    const data = {
      'bankId': 'VCB',
      'bankName': 'Vietcombank',
      'bankAccount': '0123456789',
      'accountHolder': 'le van a',
      'amount': 1250000,
      'memo': 'HD5 P101',
    };

    testWidgets('hiện số tiền, tài khoản và nội dung chuyển khoản', (tester) async {
      server.on('GET', info, data);
      await open(tester, const Scaffold(body: SingleChildScrollView(child: VietQrInlinePanel(invoiceId: 5))));
      expect(find.text('1.250.000đ'), findsOneWidget);
      expect(find.text('Vietcombank · 0123456789'), findsOneWidget);
      expect(find.text('Nội dung: HD5 P101'), findsOneWidget);
    });

    testWidgets('sao chép đúng nội dung chuyển khoản', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      server.on('GET', info, data);
      await open(tester, const Scaffold(body: SingleChildScrollView(child: VietQrInlinePanel(invoiceId: 5))));
      await tapAndSettle(tester, server, find.byTooltip('Sao chép nội dung chuyển khoản'));
      expect(copied, 'HD5 P101');
    });

    testWidgets('chưa cấu hình ngân hàng thì hiện lỗi và tải lại được', (tester) async {
      server.fail('GET', info, 400, message: 'Khu trọ chưa cấu hình tài khoản ngân hàng');
      await open(tester, const Scaffold(body: SingleChildScrollView(child: VietQrInlinePanel(invoiceId: 5))));
      expect(find.text('Khu trọ chưa cấu hình tài khoản ngân hàng'), findsOneWidget);
    });
  });
}
