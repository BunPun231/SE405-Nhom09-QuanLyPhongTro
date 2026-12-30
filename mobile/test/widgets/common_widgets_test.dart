import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/offline/offline_cache.dart';
import 'package:room_rental_mobile/presentation/widgets/offline_banner.dart';
import 'package:room_rental_mobile/presentation/widgets/online_only.dart';
import 'package:room_rental_mobile/presentation/widgets/tap_area.dart';

Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  setUp(OfflineStatus.backOnline);
  tearDown(OfflineStatus.backOnline);

  group('OnlineOnly', () {
    testWidgets('có mạng thì nút bên trong bấm được', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(OnlineOnly(child: FilledButton(onPressed: () => taps++, child: const Text('Lưu')))));
      await tester.tap(find.text('Lưu'));
      expect(taps, 1);
      expect(find.text(OnlineOnly.message), findsNothing);
    });

    testWidgets('mất mạng thì chặn bấm, làm mờ và giải thích bằng snackbar', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(OnlineOnly(child: FilledButton(onPressed: () => taps++, child: const Text('Lưu')))));
      OfflineStatus.showingCache(DateTime(2026, 1, 1));
      await tester.pump();
      await tester.tap(find.text('Lưu'), warnIfMissed: false);
      await tester.pump();
      expect(taps, 0);
      expect(find.text(OnlineOnly.message), findsOneWidget);
      final opacity = tester.widget<Opacity>(find.ancestor(of: find.text('Lưu'), matching: find.byType(Opacity)).first);
      expect(opacity.opacity, 0.45);
    });

    testWidgets('trong hộp thoại thì giải thích bằng hộp thoại và đóng được', (tester) async {
      await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(content: OnlineOnly(child: const Text('Gửi'))),
          ),
          child: const Text('Mở'),
        ),
      )));
      await tester.tap(find.text('Mở'));
      await tester.pumpAndSettle();
      OfflineStatus.showingCache(DateTime(2026, 1, 1));
      await tester.pump();
      await tester.tap(find.text('Gửi'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text(OnlineOnly.message), findsOneWidget);
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      expect(find.text(OnlineOnly.message), findsNothing);
    });

    testWidgets('mạng chậm (chưa chắc mất) thì không khóa nút', (tester) async {
      var taps = 0;
      await tester.pumpWidget(app(OnlineOnly(child: TextButton(onPressed: () => taps++, child: const Text('Lưu')))));
      OfflineStatus.showingCache(DateTime(2026, 1, 1), slow: true);
      await tester.pump();
      await tester.tap(find.text('Lưu'));
      expect(taps, 1);
    });
  });

  group('OfflineBanner', () {
    test('nhãn ghi rõ giờ và ngày của bản lưu', () {
      final at = DateTime(2026, 3, 5, 7, 4);
      expect(OfflineBanner.label(at), 'Đang offline, cập nhật lúc 07:04 05/03');
      expect(OfflineBanner.label(at, slow: true), 'Mạng chậm, đang xem bản lưu lúc 07:04 05/03');
    });

    testWidgets('chỉ hiện dải khi đang xem bản lưu', (tester) async {
      await tester.pumpWidget(app(const OfflineBanner(child: Text('Nội dung'))));
      expect(find.byIcon(Icons.cloud_off_rounded), findsNothing);
      OfflineStatus.showingCache(DateTime(2026, 3, 5, 7, 4));
      await tester.pump();
      expect(find.text('Đang offline, cập nhật lúc 07:04 05/03'), findsOneWidget);
      expect(find.text('Nội dung'), findsOneWidget);
      OfflineStatus.backOnline();
      await tester.pump();
      expect(find.byIcon(Icons.cloud_off_rounded), findsNothing);
    });

    testWidgets('nhiều bản lưu thì giữ thời điểm cũ nhất', (tester) async {
      await tester.pumpWidget(app(const OfflineBanner(child: SizedBox())));
      OfflineStatus.showingCache(DateTime(2026, 3, 5, 9, 0));
      OfflineStatus.showingCache(DateTime(2026, 3, 4, 8, 0));
      OfflineStatus.showingCache(DateTime(2026, 3, 6, 10, 0));
      await tester.pump();
      expect(find.textContaining('08:00 04/03'), findsOneWidget);
    });

    testWidgets('máy chủ trả lời lại thì mở nút nhưng banner vẫn còn', (tester) async {
      await tester.pumpWidget(app(const OfflineBanner(child: SizedBox())));
      OfflineStatus.showingCache(DateTime(2026, 3, 5, 9, 0));
      OfflineStatus.reached();
      await tester.pump();
      expect(OfflineStatus.disconnected.value, isFalse);
      expect(find.textContaining('Mạng chậm'), findsOneWidget);
    });
  });

  group('OfflineStatus', () {
    test('request chậm hỏng hẳn thì mới coi là mất mạng', () {
      OfflineStatus.showingCache(DateTime(2026), slow: true);
      OfflineStatus.lost(repliesAtStart: OfflineStatus.replies);
      expect(OfflineStatus.disconnected.value, isTrue);
    });

    test('bỏ qua lỗi muộn nếu máy chủ đã trả lời request khác', () {
      final start = OfflineStatus.replies;
      OfflineStatus.showingCache(DateTime(2026), slow: true);
      OfflineStatus.reached();
      OfflineStatus.lost(repliesAtStart: start);
      expect(OfflineStatus.disconnected.value, isFalse);
    });

    test('không còn màn hình nào xem bản lưu thì không báo mất mạng', () {
      OfflineStatus.lost(repliesAtStart: OfflineStatus.replies);
      expect(OfflineStatus.disconnected.value, isFalse);
    });

    test('request cũ trả về muộn không tắt banner', () {
      final before = DateTime.now().subtract(const Duration(minutes: 1));
      OfflineStatus.showingCache(DateTime(2026));
      OfflineStatus.backOnline(requestStartedAt: before);
      expect(OfflineStatus.savedAt.value, isNotNull);
      OfflineStatus.backOnline(requestStartedAt: DateTime.now().add(const Duration(seconds: 1)));
      expect(OfflineStatus.savedAt.value, isNull);
    });
  });

  group('TapArea', () {
    testWidgets('bấm được và khai báo là nút cho trình đọc màn hình', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
          app(TapArea(onTap: () => taps++, semanticLabel: 'Phòng 101', selected: true, child: const Text('101'))));
      await tester.tap(find.text('101'));
      expect(taps, 1);
      expect(find.bySemanticsLabel(RegExp('Phòng 101')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('không có onTap thì bấm không gây lỗi', (tester) async {
      await tester.pumpWidget(app(const TapArea(onTap: null, child: Text('Khóa'))));
      await tester.tap(find.text('Khóa'));
      expect(tester.takeException(), isNull);
    });
  });
}
