import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:room_rental_mobile/presentation/screens/auth/forgot_password_screen.dart';
import 'package:room_rental_mobile/presentation/screens/auth/login_screen.dart';
import 'package:room_rental_mobile/presentation/screens/auth/register_screen.dart';

import '../support/fake_server.dart';
import '../support/screen_harness.dart';

const login = '/api/public/auth/login';
const forgot = '/api/v1/auth/forgot-password';

Finder field(String label) => find.widgetWithText(TextField, label);

void main() {
  useSignedInSession();
  late FakeServer server;
  setUp(() => server = FakeServer());

  group('Đăng nhập', () {
    final submit = find.widgetWithText(ElevatedButton, 'Đăng nhập');

    testWidgets('bỏ trống thì nhắc nhập đủ và không gọi server', (tester) async {
      await openScreen(tester, server, const LoginScreen());
      await tapAndSettle(tester, server, submit);
      expect(find.text('Vui lòng nhập đầy đủ số điện thoại và mật khẩu.'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('sai mật khẩu thì hiện câu tiếng Việt', (tester) async {
      server.fail('POST', login, 401, code: 'INVALID_CREDENTIALS', message: 'Invalid credentials');
      await openScreen(tester, server, const LoginScreen());
      await tester.enterText(field('Số điện thoại / Email'), '0987654321');
      await tester.enterText(field('Mật khẩu'), 'sai');
      await tapAndSettle(tester, server, submit);
      expect(find.text('Số điện thoại/email hoặc mật khẩu không đúng.'), findsOneWidget);
    });

    testWidgets('mật khẩu bị che và bấm con mắt thì hiện', (tester) async {
      await openScreen(tester, server, const LoginScreen());
      bool hidden() => tester.widget<TextField>(field('Mật khẩu')).obscureText;
      expect(hidden(), isTrue);
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pump();
      expect(hidden(), isFalse);
    });
  });

  group('Đăng ký chủ trọ', () {
    final submit = find.widgetWithText(ElevatedButton, 'Tạo tài khoản');

    testWidgets('bỏ trống thì báo lỗi ở từng ô', (tester) async {
      await openScreen(tester, server, const RegisterScreen());
      await tapAndSettle(tester, server, submit);
      for (final message in [
        'Vui lòng nhập tên nhà trọ',
        'Vui lòng nhập họ và tên',
        'Vui lòng nhập số điện thoại',
        'Vui lòng nhập mật khẩu',
        'Vui lòng xác nhận mật khẩu',
      ]) {
        expect(find.text(message), findsOneWidget, reason: message);
      }
      expect(server.requests, isEmpty);
    });

    testWidgets('mật khẩu ngắn và xác nhận không khớp', (tester) async {
      await openScreen(tester, server, const RegisterScreen());
      final fields = find.byType(TextFormField);
      final count = tester.widgetList(fields).length;
      await tester.enterText(fields.at(count - 2), '123');
      await tester.enterText(fields.at(count - 1), '456');
      await tapAndSettle(tester, server, submit);
      expect(find.text('Mật khẩu phải từ 6 ký tự'), findsOneWidget);
      expect(find.text('Mật khẩu không khớp'), findsOneWidget);
    });
  });

  group('Quên mật khẩu', () {
    const identityLabel = 'Số điện thoại hoặc email';

    Future<void> submitFirstStep(WidgetTester tester) =>
        tapAndSettle(tester, server, find.byType(ElevatedButton).first);

    /// Đi tới bước nhập mã OTP, rồi gỡ màn hình ở cuối test để tắt đồng hồ đếm ngược.
    Future<void> toOtpStep(WidgetTester tester) async {
      server.on('POST', forgot, null);
      await openScreen(tester, server, const ForgotPasswordScreen());
      await tester.enterText(field(identityLabel), '0987654321');
      await submitFirstStep(tester);
    }

    testWidgets('chưa nhập số điện thoại thì nhắc', (tester) async {
      await openScreen(tester, server, const ForgotPasswordScreen());
      await submitFirstStep(tester);
      expect(find.text('Vui lòng nhập số điện thoại hoặc email'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('gửi mã thành công thì sang bước nhập OTP có đếm ngược', (tester) async {
      await toOtpStep(tester);
      expect(find.text('Nhập mã xác thực'), findsOneWidget);
      expect(find.textContaining('Gửi lại mã sau'), findsOneWidget);
      expect(server.requests.single.url.path, forgot);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('mã OTP chưa đủ 6 số thì không gửi đi', (tester) async {
      await toOtpStep(tester);
      await tester.enterText(find.byType(TextField).first, '123');
      await tapAndSettle(tester, server, find.byType(ElevatedButton).first);
      expect(find.text('Mã OTP gồm 6 chữ số'), findsOneWidget);
      expect(server.requests, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('server báo lỗi ở bước đầu thì ở lại và hiện lỗi', (tester) async {
      server.fail('POST', forgot, 429);
      await openScreen(tester, server, const ForgotPasswordScreen());
      await tester.enterText(field(identityLabel), 'a@b.vn');
      await submitFirstStep(tester);
      expect(find.text('Quên mật khẩu?'), findsOneWidget);
      expect(find.textContaining('quá nhanh'), findsOneWidget);
    });
  });
}
