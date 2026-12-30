import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/services/contract_service.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/contract_action_sheets.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/contract_detail_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

Map<String, dynamic> contractJson({String status = 'ACTIVE', String depositStatus = 'PAID'}) => {
      'id': 7,
      'contractCode': 'HD-7',
      'roomId': 1,
      'motelId': 1,
      'roomNumber': '101',
      'primaryResidentFullName': 'Ngô Quân',
      'startDate': '2026-01-01',
      'endDate': '2028-01-01',
      'rentPrice': 3000000,
      'depositAmount': 3000000,
      'status': status,
      'depositStatus': depositStatus,
    };

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  Future<void> open(WidgetTester tester, Future<void> Function(BuildContext) action) async {
    useTallScreen(tester);
    await server.run(() async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) => TextButton(onPressed: () => action(context), child: const Text('Mở'))),
        ),
      ));
      await tester.tap(find.text('Mở'));
      await settle(tester);
    });
  }

  ContractDetailResult detail({String status = 'ACTIVE', String depositStatus = 'PAID'}) =>
      ContractDetailResult.fromJson(contractJson(status: status, depositStatus: depositStatus));

  group('Thu tiền cọc', () {
    const path = '/api/contracts/7/deposit/collect';

    testWidgets('hiện số tiền và cảnh báo sẽ kích hoạt hợp đồng', (tester) async {
      await open(tester, (c) async {
        await showDepositCollectSheet(c, contractId: 7, depositAmount: 3000000, willActivate: true);
      });
      expect(find.text('3.000.000đ'), findsOneWidget);
      expect(find.textContaining('chuyển sang Đang hiệu lực'), findsOneWidget);
    });

    testWidgets('không kích hoạt thì không có cảnh báo', (tester) async {
      await open(tester, (c) async {
        await showDepositCollectSheet(c, contractId: 7, depositAmount: 1000, willActivate: false);
      });
      expect(find.textContaining('chuyển sang Đang hiệu lực'), findsNothing);
    });

    testWidgets('xác nhận thì gửi số tiền, phương thức và trả về true', (tester) async {
      server.on('POST', path, contractJson());
      bool? result;
      await open(tester, (c) async {
        result = await showDepositCollectSheet(c, contractId: 7, depositAmount: 3000000, willActivate: false);
      });
      await tapAndSettle(tester, server, find.text('Chuyển khoản'));
      await tapAndSettle(tester, server, find.text('Xác nhận đã thu cọc'));
      expect(server.last.url.path, path);
      expect(server.lastBody['paymentMethod'], 'BANK_TRANSFER');
      expect(result, isTrue);
    });

    testWidgets('server từ chối thì giữ nguyên khung và báo lỗi', (tester) async {
      server.fail('POST', path, 400, message: 'Deposit must be UNPAID to collect');
      await open(tester, (c) async {
        await showDepositCollectSheet(c, contractId: 7, depositAmount: 1000, willActivate: false);
      });
      await tapAndSettle(tester, server, find.text('Xác nhận đã thu cọc'));
      expect(find.text('Tiền cọc này đã được thu rồi.'), findsOneWidget);
      expect(find.text('Xác nhận đã thu cọc'), findsOneWidget);
    });
  });

  group('Điều chỉnh hợp đồng', () {
    testWidgets('thiếu lý do thì không gửi', (tester) async {
      await open(tester, (c) async {
        await showAdjustSheet(c, contract: detail());
      });
      final submit = find.byWidgetPredicate((w) => w is ElevatedButton || w is FilledButton);
      await tapAndSettle(tester, server, submit.last);
      expect(find.text('Vui lòng nhập lý do điều chỉnh'), findsOneWidget);
      expect(server.requests, isEmpty);
    });
  });

  group('Chi tiết hợp đồng', () {
    const base = '/api/contracts/7';

    void stubExtras() {
      server.on('GET', '$base/appendices', pageOf([]));
      server.on('GET', '$base/invoices', []);
    }

    testWidgets('lỗi tải thì giải thích', (tester) async {
      server.fail('GET', '$base/detail', 404);
      stubExtras();
      await open(tester, (c) async {
        await Navigator.push(c, MaterialPageRoute(builder: (_) => const ContractDetailScreen(contractId: 7)));
      });
      expect(find.textContaining('Không thể tải dữ liệu hợp đồng.'), findsOneWidget);
    });

    testWidgets('hợp đồng chưa thu cọc có cảnh báo, chưa có phụ lục và hóa đơn', (tester) async {
      server.on('GET', '$base/detail', contractJson(status: 'DRAFT', depositStatus: 'UNPAID'));
      stubExtras();
      await open(tester, (c) async {
        await Navigator.push(c, MaterialPageRoute(builder: (_) => const ContractDetailScreen(contractId: 7)));
      });
      expect(find.textContaining('Chưa thu cọc.'), findsOneWidget);
      expect(find.text('Chưa có phụ lục.'), findsOneWidget);
      expect(find.text('Chưa có hóa đơn.'), findsOneWidget);
      expect(find.text('Chưa có tệp đính kèm.'), findsOneWidget);
    });

    testWidgets('khách thuê xem thì không có nút hủy hợp đồng', (tester) async {
      server.on('GET', '$base/detail', contractJson());
      stubExtras();
      await open(tester, (c) async {
        await Navigator.push(
            c, MaterialPageRoute(builder: (_) => const ContractDetailScreen(contractId: 7, isManager: false)));
      });
      expect(find.textContaining('101'), findsWidgets);
      expect(find.text('Hủy hợp đồng'), findsNothing);
    });
  });
}
