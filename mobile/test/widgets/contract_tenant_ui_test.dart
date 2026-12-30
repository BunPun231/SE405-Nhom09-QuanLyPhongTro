import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/screens/manager/contracts/contract_ui.dart';
import 'package:room_rental_mobile/presentation/screens/manager/tenants/tenant_ui.dart';

Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

String iso(DateTime d) => d.toIso8601String().substring(0, 10);

void main() {
  group('Fmt (hợp đồng)', () {
    test('tiền có dấu chấm, số âm và giá trị thiếu', () {
      expect(Fmt.vnd(3500000), '3.500.000đ');
      expect(Fmt.vnd(-1000), '-1.000đ');
      expect(Fmt.vnd(12), '12đ');
      expect(Fmt.vnd(null), '—');
    });

    test('ngày và tháng kiểu Việt Nam, chuỗi lạ giữ nguyên', () {
      expect(Fmt.date('2026-06-01T10:00:00'), '01/06/2026');
      expect(Fmt.date(''), '—');
      expect(Fmt.date('sai'), 'sai');
      expect(Fmt.month('2026-06-01'), 'Tháng 06/2026');
      expect(Fmt.month(null), '—');
    });

    test('đọc số tiền người dùng gõ, không có chữ số thì null', () {
      expect(Fmt.parseMoney('3.500.000 đ'), 3500000);
      expect(Fmt.parseMoney('abc'), isNull);
    });
  });

  group('Màu và chữ trạng thái hợp đồng', () {
    final farFuture = iso(DateTime.now().add(const Duration(days: 900)));

    test('màu theo trạng thái khi còn lâu mới hết hạn', () {
      expect(contractTone('ACTIVE', farFuture), Tone.green);
      expect(contractTone('DRAFT', farFuture), Tone.violet);
      expect(contractTone('PENDING_LIQUIDATION', farFuture), Tone.amber);
      expect(contractTone('CANCELED', farFuture), Tone.red);
      expect(contractTone('CANCELLED', farFuture), Tone.red);
      expect(contractTone('LIQUIDATED', farFuture), Tone.slate);
    });

    test('quá hạn và sắp hết hạn được ưu tiên hơn trạng thái', () {
      final past = iso(DateTime.now().subtract(const Duration(days: 10)));
      final soon = iso(DateTime.now().add(const Duration(days: 5)));
      expect(contractStatusText('ACTIVE', past), 'Quá hạn');
      expect(contractTone('ACTIVE', past), Tone.red);
      expect(contractStatusText('ACTIVE', soon), 'Sắp hết hạn');
      expect(contractTone('ACTIVE', soon), Tone.amber);
      expect(contractStatusText('ACTIVE', farFuture), isNot(anyOf('Quá hạn', 'Sắp hết hạn')));
    });

    test('màu tiền cọc theo trạng thái', () {
      expect(depositTone('PAID'), Tone.green);
      expect(depositTone('UNPAID'), Tone.amber);
      expect(depositTone('REFUNDED'), Tone.slate);
      expect(depositTone('DEDUCTED'), Tone.violet);
      expect(depositTone('?'), Tone.slate);
    });
  });

  group('Thành phần giao diện hợp đồng', () {
    testWidgets('thẻ mục có tiêu đề, biểu tượng, phần phụ và các dòng thông tin', (tester) async {
      await tester.pumpWidget(app(const SectionCard(
        title: 'Thông tin thuê',
        icon: Icons.home,
        trailing: StatusBadge(label: 'Đang thuê', tone: Tone.green),
        child: Column(children: [InfoRow(label: 'Giá thuê', value: '3.000.000đ', emphasize: true)]),
      )));
      for (final text in ['Thông tin thuê', 'Đang thuê', 'Giá thuê', '3.000.000đ']) {
        expect(find.text(text), findsOneWidget);
      }
      expect(find.byIcon(Icons.home), findsOneWidget);
    });

    testWidgets('thanh tiến trình hiện tên bước hiện tại', (tester) async {
      await tester.pumpWidget(app(const StepProgress(current: 1, titles: ['Chọn phòng', 'Khách thuê', 'Xác nhận'])));
      expect(find.textContaining('Khách thuê'), findsOneWidget);
    });

    testWidgets('thanh nút của trình tạo gọi quay lại và tiếp tục', (tester) async {
      var back = 0, next = 0;
      await tester.pumpWidget(app(WizardBottomBar(onBack: () => back++, onNext: () => next++, nextLabel: 'Tiếp tục')));
      await tester.tap(find.text('Tiếp tục'));
      await tester.tap(find.byWidgetPredicate((w) => w is ButtonStyleButton).first);
      expect([back, next], [1, 1]);
    });

    testWidgets('đang gửi thì nút tiếp tục bị khóa', (tester) async {
      var next = 0;
      await tester.pumpWidget(app(WizardBottomBar(onNext: () => next++, nextLabel: 'Lưu', loading: true)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byWidgetPredicate((w) => w is ButtonStyleButton).last);
      expect(next, 0);
    });

    testWidgets('ô ngày hiện ngày đã chọn, lỗi, và mở khi bấm', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(DateField(
          label: 'Ngày bắt đầu', value: DateTime(2026, 2, 3), onTap: () => taps++, errorText: 'Ngày không hợp lệ')));
      expect(find.text('03/02/2026'), findsOneWidget);
      expect(find.text('Ngày không hợp lệ'), findsOneWidget);
      await tester.tap(find.text('03/02/2026'));
      expect(taps, 1);
    });

    testWidgets('hộp lưu ý hiện nội dung', (tester) async {
      await tester.pumpWidget(app(const NoticeBox(text: 'Cần thu cọc trước', tone: Tone.amber)));
      expect(find.text('Cần thu cọc trước'), findsOneWidget);
    });

    testWidgets('pickDate trả ngày được chọn', (tester) async {
      DateTime? picked;
      await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
          onPressed: () async => picked = await pickDate(context,
              initial: DateTime(2026, 3, 15), first: DateTime(2026), last: DateTime(2027)),
          child: const Text('Mở lịch'),
        ),
      )));
      await tester.tap(find.text('Mở lịch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2026, 3, 15));
    });
  });

  group('Nhãn khách thuê', () {
    const cases = <String, List<List<String>>>{
      'tình trạng ở': [
        ['LIVING', 'Đang ở'], ['PENDING', 'Chờ vào ở'], ['FORMER', 'Đã trả phòng'], ['?', 'Chưa có hợp đồng'],
      ],
    };

    for (final entry in cases.entries) {
      test(entry.key, () {
        for (final pair in entry.value) {
          expect(TenantLabels.residency(pair[0]), pair[1]);
        }
      });
    }

    test('hợp đồng, tài khoản và tiền cọc', () {
      expect(TenantLabels.contract('DRAFT'), 'HĐ chờ cọc');
      expect(TenantLabels.contract('LIQUIDATED'), 'HĐ đã thanh lý');
      expect(TenantLabels.contract(null), 'Chưa có hợp đồng');
      expect(TenantLabels.account('LOCKED'), 'Tài khoản bị khóa');
      expect(TenantLabels.account('INACTIVE'), 'Đã vô hiệu hóa');
      expect(TenantLabels.account('LẠ'), 'LẠ');
      expect(TenantLabels.deposit('DEDUCTED'), 'Đã trừ cọc');
      expect(TenantLabels.deposit(null), '—');
    });

    test('hóa đơn, bảo trì, giới tính, trường và hoạt động', () {
      expect(TenantLabels.invoice('PARTIAL'), 'Thu một phần');
      expect(TenantLabels.invoice('VOID'), 'Đã hủy');
      expect(TenantLabels.maintenance('ESCALATED'), 'Đã chuyển cấp');
      expect(TenantLabels.gender('FEMALE'), 'Nữ');
      expect(TenantLabels.gender(null), '—');
      expect(TenantLabels.field('idCardNumber'), 'Số CCCD');
      expect(TenantLabels.field(null), 'Thông tin');
      expect(TenantLabels.activity('AUTO_REVOKE_ACCESS'), 'Tự động thu hồi quyền truy cập');
      expect(TenantLabels.activity('KHAC'), 'KHAC');
    });

    test('mỗi tình trạng có màu phân biệt', () {
      expect(TenantLabels.residencyTone('LIVING'), isNot(TenantLabels.residencyTone('FORMER')));
      expect(TenantLabels.contractTone('ACTIVE'), isNot(TenantLabels.contractTone('CANCELED')));
      expect(TenantLabels.invoiceTone('PAID'), isNot(TenantLabels.invoiceTone('PENDING')));
      expect(TenantLabels.maintenanceTone('COMPLETED'), isNot(TenantLabels.maintenanceTone('OPEN')));
    });
  });

  group('TenantFormat', () {
    test('tiền, ngày, tháng', () {
      expect(TenantFormat.money(2500000), '2.500.000 đ');
      expect(TenantFormat.money(-500), '-500 đ');
      expect(TenantFormat.date(DateTime(2026, 1, 9)), '09/01/2026');
      expect(TenantFormat.month(DateTime(2026, 9)), 'Tháng 09/2026');
      expect(TenantFormat.date(null), '—');
    });

    test('thời gian ở đổi sang năm, tháng, ngày', () {
      expect(TenantFormat.duration(0), 'Dưới 1 ngày');
      expect(TenantFormat.duration(12), '12 ngày');
      expect(TenantFormat.duration(95), '3 tháng 5 ngày');
      expect(TenantFormat.duration(430), '1 năm 2 tháng');
    });

    test('chữ cái đại diện lấy từ tên gọi', () {
      expect(TenantFormat.initials('Nguyễn Văn đạt'), 'Đ');
      expect(TenantFormat.initials('   '), 'K');
    });

    test('ảnh data URI đi và về', () {
      final uri = toDataImageUri(base64Encode([1, 2, 3]));
      expect(uri, startsWith('data:image/jpeg;base64,'));
      expect(decodeDataImage(uri), [1, 2, 3]);
      expect(decodeDataImage('http://x'), isNull);
    });
  });

  group('Thành phần giao diện khách thuê', () {
    testWidgets('huy hiệu, dòng thông tin và thẻ', (tester) async {
      await tester.pumpWidget(app(const TenantCard(
        child: Column(children: [
          TenantBadge(label: 'Đang ở', tone: TenantTone.green, icon: Icons.check),
          TenantInfoRow(icon: Icons.phone, label: 'Số điện thoại', value: '0901', trailing: Text('Gọi')),
        ]),
      )));
      for (final text in ['Đang ở', 'Số điện thoại', '0901', 'Gọi']) {
        expect(find.text(text), findsOneWidget);
      }
    });

    testWidgets('ảnh đại diện không có hình thì hiện chữ cái', (tester) async {
      await tester.pumpWidget(app(const TenantAvatar(name: 'Lê Hà')));
      expect(find.text('H'), findsOneWidget);
    });

    testWidgets('màn hình trống có nút hành động khi được truyền', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(TenantEmptyState(
          icon: Icons.people, title: 'Chưa có khách', message: 'Thêm khách mới', actionLabel: 'Thêm', onAction: () => taps++)));
      await tester.tap(find.text('Thêm'));
      expect(taps, 1);
      await tester.pumpWidget(app(const TenantEmptyState(icon: Icons.people, title: 'Trống')));
      expect(find.byWidgetPredicate((w) => w is ButtonStyleButton), findsNothing);
    });

    testWidgets('ô ảnh chưa có hình vẫn hiện nhãn', (tester) async {
      await tester.pumpWidget(app(const TenantImageBox(label: 'CCCD mặt trước', url: null)));
      expect(find.textContaining('CCCD mặt trước'), findsOneWidget);
    });
  });
}
