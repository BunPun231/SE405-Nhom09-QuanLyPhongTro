import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/offline/outbox.dart';
import 'package:room_rental_mobile/core/offline/outbox_store.dart';
import 'package:room_rental_mobile/presentation/widgets/outbox_list.dart';
import 'package:room_rental_mobile/presentation/widgets/outbox_strip.dart';
import 'package:room_rental_mobile/presentation/widgets/proof_image.dart';
import 'package:room_rental_mobile/presentation/widgets/session_expired_strip.dart';

Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
const dataPng = 'data:image/png;base64,$png';

OutboxItem item(String id, {String kind = 'meter', bool failed = false, String? error, String? title}) => OutboxItem(
      id: id,
      userId: 'u',
      kind: kind,
      dedupeKey: id,
      title: title ?? 'Mục $id',
      payload: const {},
      createdAt: DateTime(2026, 4, 2, 6, 5),
      failed: failed,
      error: error,
    );

void main() {
  tearDown(() {
    Outbox.items.value = const [];
    Outbox.sendingId.value = null;
  });

  group('OutboxList', () {
    testWidgets('trống thì không chiếm chỗ', (tester) async {
      await tester.pumpWidget(app(const OutboxList()));
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('mục chờ gửi hiện giờ lưu, chỉ có nút Xóa', (tester) async {
      Outbox.items.value = [item('1', title: 'Chỉ số phòng 101')];
      await tester.pumpWidget(app(const OutboxList()));
      expect(find.text('Chỉ số phòng 101'), findsOneWidget);
      expect(find.text('Lưu lúc 06:05 02/04'), findsOneWidget);
      expect(find.text('Chờ gửi, sẽ tự gửi khi có mạng'), findsOneWidget);
      expect(find.text('Xóa'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
    });

    testWidgets('mục bị từ chối hiện lý do và nút Thử lại', (tester) async {
      Outbox.items.value = [item('1', failed: true, error: 'Phòng đã trống')];
      await tester.pumpWidget(app(const OutboxList()));
      expect(find.text('Chưa gửi được: Phòng đã trống'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
    });

    testWidgets('đang gửi thì không cho xóa', (tester) async {
      Outbox.items.value = [item('1')];
      Outbox.sendingId.value = '1';
      await tester.pumpWidget(app(const OutboxList()));
      expect(find.text('Đang gửi…'), findsOneWidget);
      expect(find.text('Xóa'), findsNothing);
    });

    testWidgets('lọc theo loại', (tester) async {
      Outbox.items.value = [item('1'), item('2', kind: 'ticket')];
      await tester.pumpWidget(app(const OutboxList(kind: 'ticket')));
      expect(find.text('Mục 2'), findsOneWidget);
      expect(find.text('Mục 1'), findsNothing);
    });

    testWidgets('bấm Xóa rồi Giữ lại thì mục vẫn còn', (tester) async {
      Outbox.items.value = [item('1')];
      await tester.pumpWidget(app(const OutboxList()));
      await tester.tap(find.text('Xóa'));
      await tester.pumpAndSettle();
      expect(find.text('Xóa mục chưa gửi?'), findsOneWidget);
      await tester.tap(find.text('Giữ lại'));
      await tester.pumpAndSettle();
      expect(find.text('Mục 1'), findsOneWidget);
    });
  });

  group('OutboxStrip', () {
    testWidgets('ẩn khi hàng đợi trống, đếm số mục đang chờ', (tester) async {
      await tester.pumpWidget(app(const OutboxStrip()));
      expect(find.byType(InkWell), findsNothing);
      Outbox.items.value = [item('1'), item('2')];
      await tester.pump();
      expect(find.text('2 mục chờ gửi'), findsOneWidget);
    });

    testWidgets('có mục lỗi thì ưu tiên báo số mục lỗi', (tester) async {
      Outbox.items.value = [item('1'), item('2', failed: true, error: 'x')];
      await tester.pumpWidget(app(const OutboxStrip()));
      expect(find.text('1 mục chưa gửi được, chạm để xem'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    });
  });

  group('SessionExpiredStrip', () {
    testWidgets('không có mục chờ thì chỉ mời đăng nhập lại và bấm được', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(SessionExpiredStrip(userId: null, tenantId: null, onTap: () => taps++)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Phiên đăng nhập đã hết hạn. Chạm để đăng nhập lại.'));
      expect(taps, 1);
    });
  });

  group('Ảnh minh chứng', () {
    final bytes = base64Decode(png);

    test('giải mã data URI, chuỗi khác hoặc hỏng trả null', () {
      expect(decodeDataImage(dataPng), bytes);
      expect(decodeDataImage(null), isNull);
      expect(decodeDataImage('https://a/b.png'), isNull);
      expect(decodeDataImage('data:image/png;base64'), isNull);
      expect(decodeDataImage('data:image/png;base64,@@@'), isNull);
    });

    test('đóng gói byte thành data URI đúng loại ảnh', () {
      String mime(List<int> head) => toDataImage(Uint8List.fromList(head)).split(';').first;
      expect(mime(bytes), 'data:image/png');
      expect(mime([0x47, 0x49, 0x46, 0x38]), 'data:image/gif');
      expect(mime([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]), 'data:image/webp');
      expect(mime([0xFF, 0xD8, 0xFF]), 'data:image/jpeg');
      expect(mime([0x52, 0x49]), 'data:image/jpeg');
    });

    test('đóng gói rồi giải mã ra đúng byte ban đầu', () {
      expect(decodeDataImage(toDataImage(bytes)), bytes);
    });

    testWidgets('data URI vẽ từ bộ nhớ, đường dẫn thường tải qua mạng', (tester) async {
      await tester.pumpWidget(app(const ProofImage(dataPng, height: 50)));
      expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
      await tester.pumpWidget(app(const ProofImage('https://example.invalid/a.png', height: 50)));
      expect(tester.widget<Image>(find.byType(Image)).image, isA<NetworkImage>());
    });

    testWidgets('bấm ảnh đã có thì mở xem lớn kèm nút đóng', (tester) async {
      await tester.pumpWidget(app(ProofImageField(label: 'Ảnh công tơ', value: dataPng, onChanged: (_) {})));
      await tester.tap(find.byType(ProofImage));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('chưa có ảnh thì bấm vào hiện lựa chọn chụp hoặc chọn', (tester) async {
      var changed = 0;
      await tester.pumpWidget(app(ProofImageField(label: 'Ảnh', value: '', onChanged: (_) => changed++)));
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      expect(find.text('Chụp ảnh'), findsOneWidget);
      expect(find.text('Chọn từ thư viện'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(changed, 0);
    });

    testWidgets('đang tải ảnh thì không mở bộ chọn', (tester) async {
      await tester.pumpWidget(app(ProofImageField(label: 'Ảnh', value: null, loading: true, onChanged: (_) {})));
      await tester.tap(find.byType(InkWell).first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Chụp ảnh'), findsNothing);
    });
  });
}
