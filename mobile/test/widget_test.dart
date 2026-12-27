import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Mở app khi chưa đăng nhập thì vào màn Đăng nhập', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const RoomRentalMobileApp());
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Đăng nhập'), findsWidgets);
    expect(find.text('Quên mật khẩu?'), findsOneWidget);
  });
}
