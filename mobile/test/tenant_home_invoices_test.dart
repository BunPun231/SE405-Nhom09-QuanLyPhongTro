import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:room_rental_mobile/presentation/screens/tenant/tenant_home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('không tải được hóa đơn thì không báo là không có hóa đơn nào', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: TenantHomeScreen(onNavigateTab: (_) {}))));
      await tester.pumpAndSettle();
    }, () => MockClient((_) async => throw http.ClientException('mất mạng')));
    expect(find.textContaining('Chưa tải được hóa đơn'), findsOneWidget);
    expect(find.textContaining('Thật tuyệt vời'), findsNothing);
  });
}
