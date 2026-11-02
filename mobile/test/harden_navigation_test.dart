import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/core/models/app_models.dart';
import 'package:room_rental_mobile/presentation/screens/main_navigation_screen.dart';
import 'package:room_rental_mobile/presentation/widgets/mobile_bottom_nav.dart';
import 'package:room_rental_mobile/presentation/widgets/tap_area.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MainNavigationScreen(initialRole: UserRole.technician, userName: 'Test'),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  String currentPage(WidgetTester tester) =>
      tester.widget<MobileBottomNav>(find.byType(MobileBottomNav)).currentPage;

  testWidgets('Back quay về trang trước thay vì thoát app', (tester) async {
    await pumpShell(tester);
    expect(currentPage(tester), 'tasks');

    await tester.tap(find.text('Tài khoản'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(currentPage(tester), 'profile');

    // Đang ở trang con: PopScope chặn thoát và đưa về trang trước.
    final popScope = tester.widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope).first);
    expect(popScope.canPop, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(currentPage(tester), 'tasks');

    // Về tới trang mặc định thì cho phép thoát.
    expect(tester.widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope).first).canPop, isTrue);
  });

  testWidgets('Back đóng menu đang mở trước', (tester) async {
    await pumpShell(tester);
    await tester.tap(find.byTooltip('Mở menu'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Đóng menu'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Đóng menu'), findsNothing);
    expect(currentPage(tester), 'tasks');
  });

  testWidgets('Không còn thông báo giả, chuông không có chấm đỏ', (tester) async {
    await pumpShell(tester);
    expect(find.byTooltip('Thông báo'), findsOneWidget);
    await tester.tap(find.byTooltip('Thông báo'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Chưa có thông báo nào.'), findsOneWidget);
    expect(find.textContaining('P101'), findsNothing);
  });

  testWidgets('TapArea được TalkBack đọc là nút có trạng thái chọn', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TapArea(onTap: () {}, selected: true, child: const Text('Trống')),
      ),
    ));
    expect(
      tester.getSemantics(find.byType(TapArea)),
      matchesSemantics(
        isButton: true, hasEnabledState: true, isEnabled: true,
        hasSelectedState: true, isSelected: true, hasTapAction: true,
        isFocusable: true, hasFocusAction: true, label: 'Trống',
      ),
    );
    handle.dispose();
  });
}
